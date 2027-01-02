import { chainName, findSidechain, l1Name, type Sidechain, sidechainsByName } from '@/lib/connect/active';
import type { Grant, GrantStore } from '@/lib/connect/grants';
import {
  type ConnectChain,
  type ConnectNetwork,
  type ConnectRequest,
  type ConnectResult,
  errorCode,
  SiteError,
  signInText,
} from '@/lib/connect/protocol';
import type { SiteStore } from '@/lib/connect/site-addresses';
import { solanaSlot } from '@/lib/solana';
import { fromBase58, parseTransaction, type SolanaEffect, signerIndex, simulationEffect, withSignature } from '@/lib/solana-tx';
import { toBase64, toHex } from '@/lib/wallet/bytes';
import type { BrowserWalletApi } from '@/lib/wallet/types';
import { PasskeyCancelled } from '@/lib/wallet/webauthn';

/** What the approve screen shows. */
export type Prompt =
  | { kind: 'connect'; chains: string[]; sidechains?: Sidechain[] }
  | { kind: 'payment'; chain: ConnectChain; sidechain?: Sidechain; to: string; amountSats: bigint; feeSats: bigint; totalSats: bigint }
  | { kind: 'signIn'; statement: string; text: string }
  | { kind: 'signMessage'; address: string; message: string }
  /** `effect` is undefined when the simulation failed. */
  | { kind: 'solanaTransaction'; effect?: SolanaEffect };

/** The Solana RPC calls of the popup. */
export interface SolanaRpc {
  /** The simulateTransaction result of a base64 transaction, with the account of address. */
  simulate(transaction: string, address: string): Promise<unknown>;
  /** Sends a signed base64 transaction. Returns its base58 signature. */
  send(transaction: string): Promise<string>;
}

export interface ConnectDeps {
  /** The site origin, from the browser. */
  origin: string;
  network: ConnectNetwork;
  walletId: string;
  wallet: Pick<BrowserWalletApi, 'connect' | 'previewSend' | 'send' | 'feeRate' | 'solanaAddress' | 'addSolanaAddress' | 'solanaSign'>;
  solana: SolanaRpc;
  grants: GrantStore;
  sites: SiteStore;
  /** Shows the approve screen. Resolves true when the user approves. */
  ask(prompt: Prompt): Promise<boolean>;
  /** Called after the user changes the grant. The grant holds only its active chains. */
  onGrant?(grant: Grant): void;
  /** Unix milliseconds. Default: Date.now. */
  now?: () => number;
}

const rejected = () => new SiteError(errorCode.userRejected, 'the user refused the request');
const noGrant = () => new SiteError(errorCode.unauthorized, 'the site has no grant for this chain');

async function grantFor(deps: ConnectDeps, chain?: ConnectChain): Promise<Grant> {
  const grant = await deps.grants.get(deps.walletId, deps.origin);
  if (grant === undefined || (chain !== undefined && !grant.chains.includes(chain))) {
    throw noGrant();
  }
  return grant;
}

const unsupported = () => new SiteError(errorCode.chainUnsupported, 'the wallet supports none of these chains');
const inactive = () => new SiteError(errorCode.chainUnsupported, 'this chain is not active');

/** `names` without duplicates, with L1 first. */
function sortNames(names: string[]): string[] {
  const unique = [...new Set(names)].sort();
  return [...unique.filter((n) => n === l1Name), ...unique.filter((n) => n !== l1Name)];
}

/** The access name of the Solana sidechain, on eCash slot 8. */
export const solanaName = 'solana';

/** The active sidechains by name, with Solana by its slot on eCash. It reads no list when `names` has only L1. */
async function liveSidechains(deps: ConnectDeps, names: string[]): Promise<Map<string, Sidechain>> {
  if (!names.some((n) => n !== l1Name)) {
    return new Map();
  }
  const list = await deps.wallet.connect.activeSidechains();
  const byName = sidechainsByName(list);
  byName.delete(solanaName);
  if (deps.network === 'ecash' && list.some((s) => s.slot === solanaSlot)) {
    byName.set(solanaName, { title: 'Solana', slot: solanaSlot });
  }
  return byName;
}

/** The active sidechain of `chain`, or undefined for L1. Refuses a chain that is not active. */
async function requireActive(deps: ConnectDeps, chain: ConnectChain): Promise<Sidechain | undefined> {
  if (chain === 'l1') {
    return undefined;
  }
  const found = findSidechain(await deps.wallet.connect.activeSidechains(), chain);
  if (found === undefined) {
    throw inactive();
  }
  return found;
}

async function approve(deps: ConnectDeps, prompt: Prompt): Promise<void> {
  if (!(await deps.ask(prompt))) {
    throw rejected();
  }
}

async function openSite(deps: ConnectDeps, known?: string): Promise<string> {
  const { connect: wallet } = deps.wallet;
  const identityKey = await deps.sites.locked(async () => known ?? toHex(await wallet.siteKeys(deps.origin, deps.sites)));
  await wallet.watchSites();
  return identityKey;
}

async function connect(deps: ConnectDeps, asked: string[]): Promise<ConnectResult> {
  const names = asked.map(chainName);
  const old = await deps.grants.get(deps.walletId, deps.origin);
  const granted = old?.chains ?? [];
  const wanted = sortNames([...names, ...granted]);
  const before = await liveSidechains(deps, wanted);
  const active = wanted.filter((n) => n === l1Name || before.has(n));
  const chains = active.filter((n) => names.includes(n));
  if (chains.length === 0) {
    throw unsupported();
  }
  if (old !== undefined && chains.every((n) => granted.includes(n))) {
    return { network: deps.network, chains: active.filter((n) => granted.includes(n)), identityKey: old.identityKey };
  }
  const sidechains = chains.flatMap((n) => before.get(n) ?? []);
  await approve(deps, { kind: 'connect', chains, sidechains: sidechains.length > 0 ? sidechains : undefined });
  const after = await liveSidechains(deps, wanted);
  // The user approved the slot on the screen, not a later one.
  const approved = chains.filter((n) => n === l1Name || (after.has(n) && after.get(n)?.slot === before.get(n)?.slot));
  if (approved.length === 0) {
    throw unsupported();
  }
  const identityKey = await openSite(deps, old?.identityKey);
  const grant: Grant = {
    origin: deps.origin,
    walletId: deps.walletId,
    chains: sortNames([...granted, ...approved]),
    identityKey,
    createdAt: old?.createdAt ?? (deps.now ?? Date.now)(),
  };
  await deps.grants.put(grant);
  const usable = grant.chains.filter((n) => n === l1Name || after.has(n));
  deps.onGrant?.({ ...grant, chains: usable });
  return { network: deps.network, chains: usable, identityKey };
}

async function getAddress(deps: ConnectDeps, chain: ConnectChain): Promise<ConnectResult> {
  await grantFor(deps, chain);
  await requireActive(deps, chain);
  return { address: await deps.sites.locked(() => deps.wallet.connect.newAddress(deps.origin, chain, deps.sites)) };
}

async function sendTransfer(deps: ConnectDeps, chain: ConnectChain, to: string, amountSats: bigint): Promise<ConnectResult> {
  await grantFor(deps, chain);
  const sidechain = await requireActive(deps, chain);
  const rate = chain === 'l1' ? await deps.wallet.feeRate() : undefined;
  const preview = await (chain === 'l1' || chain === 'thunder'
    ? deps.wallet.previewSend(chain, to, amountSats, rate)
    : deps.wallet.connect.previewSend(chain, to, amountSats)
  ).catch(() => {
    throw new SiteError(errorCode.internal, 'the wallet cannot make this payment');
  });
  await approve(deps, { kind: 'payment', chain, sidechain, to, amountSats, feeSats: preview.feeSats, totalSats: preview.totalSats });
  // Another device can have given an address since this wallet read the vault.
  await deps.sites.locked(() => deps.wallet.connect.watchSites());
  // After the approval, so that a site cannot test silently which addresses are in the wallet.
  if (deps.wallet.connect.owns(chain, to)) {
    throw new SiteError(errorCode.invalidParams, 'the receiver is an address of this wallet');
  }
  if ((await requireActive(deps, chain))?.slot !== sidechain?.slot) {
    throw inactive();
  }
  return {
    txid: await (chain === 'l1' || chain === 'thunder'
      ? deps.wallet.send(chain, to, amountSats, rate)
      : deps.wallet.connect.send(chain, to, amountSats)),
  };
}

async function signIn(deps: ConnectDeps, statement: string, nonce: string): Promise<ConnectResult> {
  const grant = await grantFor(deps);
  const text = signInText({
    origin: deps.origin,
    identityKey: grant.identityKey,
    statement,
    network: deps.network,
    nonce,
    issuedAt: new Date((deps.now ?? Date.now)()),
  });
  await approve(deps, { kind: 'signIn', statement, text });
  return { text, signature: toHex(await deps.wallet.connect.signIn(deps.origin, text)) };
}

async function signAddressMessage(deps: ConnectDeps, address: string, message: string): Promise<ConnectResult> {
  await grantFor(deps, 'l1');
  if (!deps.wallet.connect.gave(deps.origin, address)) {
    throw new SiteError(errorCode.unauthorized, 'the wallet did not give this address to the site');
  }
  await approve(deps, { kind: 'signMessage', address, message });
  return { signature: await deps.wallet.connect.proveAddress(deps.origin, address, message) };
}

/** Refuses a site with no Solana grant, and a network where Solana is not active. */
async function solanaGrant(deps: ConnectDeps): Promise<void> {
  const grant = await grantFor(deps);
  if (!grant.chains.includes(solanaName)) {
    throw noGrant();
  }
  if (!(await liveSidechains(deps, [solanaName])).has(solanaName)) {
    throw inactive();
  }
}

/** The Solana address of the wallet. A wallet made before it asks the passkey one time. */
async function solanaAddress(deps: ConnectDeps): Promise<string> {
  const known = deps.wallet.solanaAddress();
  if (known !== undefined) {
    return known;
  }
  await deps.wallet.addSolanaAddress();
  const added = deps.wallet.solanaAddress();
  if (added === undefined) {
    throw new Error('the wallet has no Solana address');
  }
  return added;
}

async function getSolanaAccount(deps: ConnectDeps): Promise<ConnectResult> {
  await solanaGrant(deps);
  return { address: await solanaAddress(deps) };
}

async function signSolanaTransaction(deps: ConnectDeps, bytes: Uint8Array, send: boolean): Promise<ConnectResult> {
  await solanaGrant(deps);
  const address = await solanaAddress(deps);
  let tx: ReturnType<typeof parseTransaction>;
  try {
    tx = parseTransaction(bytes);
  } catch {
    throw new SiteError(errorCode.invalidParams, 'the transaction is not a Solana transaction');
  }
  const index = signerIndex(tx, fromBase58(address));
  if (index === undefined) {
    throw new SiteError(errorCode.invalidParams, 'the wallet key does not sign this transaction');
  }
  // A failed simulation shows on the approve screen, which then cannot sign.
  const effect = await deps.solana
    .simulate(toBase64(bytes), address)
    .then((result) => simulationEffect(result, index))
    .catch(() => undefined);
  await approve(deps, { kind: 'solanaTransaction', effect });
  if (effect === undefined) {
    throw rejected();
  }
  const signed = toBase64(withSignature(tx, index, await deps.wallet.solanaSign(tx.message)));
  return send ? { signature: await deps.solana.send(signed) } : { transaction: signed };
}

async function signSolanaMessage(deps: ConnectDeps, message: string): Promise<ConnectResult> {
  await solanaGrant(deps);
  const address = await solanaAddress(deps);
  await approve(deps, { kind: 'signMessage', address, message });
  return { signature: toBase64(await deps.wallet.solanaSign(new TextEncoder().encode(message))) };
}

function dispatch(deps: ConnectDeps, request: ConnectRequest): Promise<ConnectResult> {
  switch (request.method) {
    case 'connect':
      return connect(deps, request.params.chains);
    case 'getAddress':
      return getAddress(deps, request.params.chain);
    case 'sendTransfer':
      return sendTransfer(deps, request.params.chain, request.params.to, request.params.amountSats);
    case 'signIn':
      return signIn(deps, request.params.statement, request.params.nonce);
    case 'signAddressMessage':
      return signAddressMessage(deps, request.params.address, request.params.message);
    case 'getSolanaAccount':
      return getSolanaAccount(deps);
    case 'signSolanaTransaction':
      return signSolanaTransaction(deps, request.params.transaction, false);
    case 'signAndSendSolanaTransaction':
      return signSolanaTransaction(deps, request.params.transaction, true);
    case 'signSolanaMessage':
      return signSolanaMessage(deps, request.params.message);
  }
}

/** Answers one site request. Every failure is a SiteError whose message holds no wallet data. */
export async function handleRequest(deps: ConnectDeps, request: ConnectRequest): Promise<ConnectResult> {
  try {
    return await dispatch(deps, request);
  } catch (err) {
    if (err instanceof SiteError) {
      throw err;
    }
    if (err instanceof PasskeyCancelled) {
      throw rejected();
    }
    throw new SiteError(errorCode.internal, 'the wallet could not do the request');
  }
}
