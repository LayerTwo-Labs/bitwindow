import { create } from '@bufbuild/protobuf';
import { addressBatches } from '@/lib/wallet/address-batches';
import { createClient, type Transport } from '@connectrpc/connect';
import { DrivechainEventKind } from '@/gen/drivechain/v1/drivechain_pb';
import { BitNamesService } from '@/gen/web/v1/bitnames_pb';
import {
  type Address,
  AddressSchema,
  Chain,
  ChainService,
  type ChainState,
  type Utxo,
  UtxoSchema,
  type WalletState,
} from '@/gen/web/v1/chain_pb';
import { CoinshiftService } from '@/gen/web/v1/coinshift_pb';
import { type WatchEvent, WatchService } from '@/gen/web/v1/watch_pb';
import type { Claim } from '@/lib/bitnames';
import { encodeEnvelope, messagePayload, signedText } from '@/lib/bitnames-chat';
import { commentSignatureLen, encodeComment } from '@/lib/coin-news-codec';
import { accountLimit, activePaymentSlots, addressGap, type PaymentSidechain, paymentAccount } from '@/lib/connect/accounts';
import { type ConnectChain, errorCode, SiteError } from '@/lib/connect/protocol';
import { publicChains, type WebSidechain } from '@/lib/mode';
import { sideFeeSats } from '@/lib/sidechains';
import { bitnamesAddressText, bitnamesOutPoint } from '@/lib/wallet/browser-bitnames';
import { coinshiftAddressText, coinshiftOutPoint, escrowOf } from '@/lib/wallet/browser-coinshift';
import { fromHex, toHex } from '@/lib/wallet/bytes';
import { defaultFeeTarget, minFeeRate } from '@/lib/wallet/fees';
import { publicReadClient } from '@/lib/wallet/public-read';
import { bitnamesDepositTxid, bitnamesOutputMature, depositTxid, thunderOutputMature } from '@/lib/wallet/thunder-maturity';
import { truthcoinDepositTxid, truthcoinOutputMature } from '@/lib/wallet/truthcoin-maturity';
import { type PowNonce, workerPowNonce } from '@/lib/wallet/truthcoin-pow';
import { splitSigned, tradePrevBlockHash, txInputCount, txValueOutputs } from '@/lib/wallet/truthcoin-tx';
import {
  type BitNamesWallet,
  type BrowserWalletApi,
  type ChainCoin,
  type ChainId,
  type ClaimStore,
  type CoinOrigin,
  type CoinshiftWallet,
  type ConnectWallet,
  type DepositChain,
  type DepositOutput,
  InsufficientFunds,
  type L1Data,
  type L1Fee,
  type L1SendPreview,
  type L1SendRequest,
  type SendPreview,
  type SentMessage,
  type SentStore,
  type SiteRecord,
  type SiteUpdate,
  type SiteWriter,
  type TruthcoinBallotRequest,
  type TruthcoinSealed,
  type TruthcoinTradeRequest,
  type WalletBalance,
  type WalletDeposit,
  type WalletListener,
  type WalletTx,
  type WalletUtxo,
} from '@/lib/wallet/types';
import type { SeedSource, VaultWallet } from '@/lib/wallet/vault';
import {
  type BitNamesUtxo,
  bitnamesClaim,
  bitnamesDecryptWith,
  bitnamesEncrypt,
  bitnamesEncryptionXpubkey,
  bitnamesSignMessageWithKeys,
  bitnamesTransfer,
  bitnamesTransferWithKeys,
  bitnamesUpdate,
  bitnamesWithdrawal,
  buildL1Data,
  buildL1Send,
  connectL1Addresses,
  connectSiteAccount,
  type CoinshiftUtxo,
  coinNewsSignComment,
  coinshiftPaymentCommitment,
  coinshiftSwapAccept,
  coinshiftSwapCancel,
  coinshiftSwapClaim,
  coinshiftSwapCreate,
  coinshiftWithdrawal,
  connectSidechainAddresses,
  connectSignIn,
  connectSiteKey,
  type DepositCtip,
  type L1Deposit,
  type L1Built,
  type L1Utxo,
  l1Addresses,
  loadWalletCore,
  parseBitnamesAddress,
  parseCoinshiftAddress,
  parseDeposit,
  parseThunderAddress,
  parseTruthcoinAddress,
  signL1,
  signMessage,
  signSiteMessageBip322,
  solanaAddressText,
  solanaSign,
  type ThunderOutPoint,
  type ThunderUtxo,
  type TruthcoinBallot,
  type TruthcoinOutPoint,
  type TruthcoinSpentCoin,
  type TruthcoinTrade,
  type TruthcoinUtxo,
  thunderDepositAddress,
  thunderTransfer,
  thunderWithdrawal,
  truthcoinAmplifyBeta,
  truthcoinBuy,
  truthcoinBuyFees,
  truthcoinDepositAddress,
  truthcoinRevealBallot,
  truthcoinSealBallot,
  truthcoinTrade,
  truthcoinTradeChange,
  truthcoinTransfer,
  truthcoinTransferFee,
  truthcoinTransferVotecoin,
  truthcoinWithdrawal,
  type WalletNetwork,
} from '@/lib/wallet-core';

/** The longest wait before the wallet opens the Watch stream again. */
const maxReconnectMs = 30_000;

/** Unused addresses the wallet watches after the last used one, on each branch. */
export const gapLimit = 20;

/** Lost claims of one address before the wallet takes the next one. A device that stopped can leave its claim. */
const maxLostClaims = 8;

type Branch = 'receive' | 'change' | WebSidechain;
const allBranches: Branch[] = ['receive', 'change', 'thunder', 'truthcoin', 'coinshift', 'bitnames'];

/** The branches that the wallet watches: L1 and each sidechain in chains. */
export function watchedBranches(chains: ReadonlySet<WebSidechain>): Branch[] {
  return allBranches.filter((b) => b === 'receive' || b === 'change' || chains.has(b));
}

const branches = watchedBranches(publicChains);

/** The Truthcoin key index of the voter address. Receive and change addresses start after it. */
const truthcoinVoterIndex = 0;

/** The least Truthcoin fee rate, in sat per byte. */
const truthcoinFeeRate = 1n;

/** Change addresses after the first unused one whose signing keys a chat send prompt also derives. */
const chatChangeLookahead = 20;

interface WalletAddress {
  branch: Branch;
  index: number;
  /** L1 scriptPubKey or the 20 sidechain address bytes. */
  value: Uint8Array;
  text: string;
  /** Set for address `index` of the payment keys that `origin` names. `slot` is the slot of a sidechain address. */
  site?: { origin: string; account: string; slot?: number };
}

const branchChains: Record<Branch, Chain> = {
  receive: Chain.L1,
  change: Chain.L1,
  thunder: Chain.THUNDER,
  truthcoin: Chain.TRUTHCOIN,
  coinshift: Chain.COINSHIFT,
  bitnames: Chain.BITNAMES,
};
const chainOf = (branch: Branch) => branchChains[branch];
const chainId = (chain: Chain): ChainId => (chain === Chain.THUNDER ? 'thunder' : 'l1');
const toChain = (chain: ConnectChain) => (chain === 'l1' ? Chain.L1 : branchChains[chain]);
const addressKey = (chain: Chain, value: Uint8Array) => `${chain}:${toHex(value)}`;
const outputKey = (chain: Chain, txid: Uint8Array, vout: number) => `${chain}:${toHex(txid)}:${vout}`;

/** Hex txid in display order. L1 txids reverse; Thunder txids do not. */
export function txidHex(chain: Chain, txid: Uint8Array): string {
  return toHex(chain === Chain.L1 ? txid.slice().reverse() : txid);
}

/** The base58 form of 20 Thunder address bytes. */
export function thunderAddressText(address: Uint8Array): string {
  // The deposit form is s<slot>_<base58>_<checksum>.
  return thunderDepositAddress(address).split('_')[1];
}

/** The base58 form of 20 Truthcoin address bytes. */
export function truthcoinAddressText(address: Uint8Array): string {
  // The deposit form is s<slot>_<base58>_<checksum>.
  return truthcoinDepositAddress(address).split('_')[1];
}

const sideAddressText: Record<WebSidechain, (address: Uint8Array) => string> = {
  thunder: thunderAddressText,
  truthcoin: truthcoinAddressText,
  coinshift: coinshiftAddressText,
  bitnames: bitnamesAddressText,
};

const parseSideAddress: Record<PaymentSidechain, (address: string) => Uint8Array> = {
  thunder: parseThunderAddress,
  bitnames: parseBitnamesAddress,
  truthcoin: parseTruthcoinAddress,
};

function truthcoinOutPoint(utxo: Utxo): TruthcoinOutPoint {
  const kind = utxo.truthcoinOutpoint?.kind;
  switch (kind?.case) {
    case 'regular':
      return { regular: { txid: kind.value.txid, vout: kind.value.vout } };
    case 'coinbase':
      return { coinbase: { txid: kind.value.txid, vout: kind.value.vout } };
    case 'deposit':
      return { deposit: { txid: kind.value.txid, vout: kind.value.vout } };
    case 'payout':
      return { payout: { hash: kind.value.hash, vout: kind.value.vout } };
    case 'unsuccessfulWithdrawal':
      return {
        unsuccessfulWithdrawal: { m6id: kind.value.m6id, height: kind.value.height, vout: kind.value.vout },
      };
    default:
      throw new Error('a Truthcoin output has no outpoint');
  }
}

const coinOrigins: Record<NonNullable<NonNullable<Utxo['thunderOutpoint']>['kind']['case']>, CoinOrigin> = {
  regular: 'regular',
  coinbase: 'coinbase',
  deposit: 'deposit',
  unsuccessfulWithdrawal: 'returned',
};

function thunderOutPoint(utxo: Utxo): ThunderOutPoint {
  const kind = utxo.thunderOutpoint?.kind;
  switch (kind?.case) {
    case 'regular':
      return { regular: { txid: kind.value.txid, vout: kind.value.vout } };
    case 'coinbase':
      return { coinbase: { txid: kind.value.txid, vout: kind.value.vout } };
    case 'deposit':
      return { deposit: { txid: kind.value.txid, vout: kind.value.vout } };
    case 'unsuccessfulWithdrawal':
      return {
        unsuccessfulWithdrawal: { m6id: kind.value.m6id, height: kind.value.height, vout: kind.value.vout },
      };
    default:
      throw new Error('a Thunder output has no outpoint');
  }
}

/** The coins in the order a send tries them. */
export function orderCoins(coins: L1Utxo[], order: NonNullable<L1SendRequest['order']>): L1Utxo[] {
  if (order === 'random') {
    const out = [...coins];
    for (let i = out.length - 1; i > 0; i--) {
      const j = crypto.getRandomValues(new Uint32Array(1))[0] % (i + 1);
      [out[i], out[j]] = [out[j], out[i]];
    }
    return out;
  }
  const sign = order === 'largest' ? -1 : 1;
  return [...coins].sort((a, b) => (a.valueSats === b.valueSats ? 0 : a.valueSats < b.valueSats ? -sign : sign));
}

// The most txids that GetTransactions takes.
const maxTxids = 1000;

// The size of one P2WPKH input, the step of the fee guess when the core gives no shortfall.
const inputVBytes = 68;

function sum(values: bigint[]): bigint {
  return values.reduce((a, b) => a + b, 0n);
}

/** An output of a send to this wallet: its output index, value and own address bytes. */
interface LocalChange {
  vout: number;
  valueSats: bigint;
  address: Uint8Array;
}

/** A transaction that this wallet broadcast and that the server state does not show yet. */
interface LocalSend {
  chain: Chain;
  txid: Uint8Array;
  /** The outputs it spends, as `outputKey`. */
  inputs: ReadonlySet<string>;
  /** Its outputs to this wallet. */
  owned: Utxo[];
  tx: Omit<WalletTx, 'chain'>;
}

/** The outputs of local sends, as `outputKey`. */
function localOutputs(sends: LocalSend[]): Set<string> {
  return new Set(sends.flatMap((p) => p.owned.map((u) => outputKey(p.chain, u.txid, u.vout))));
}

/**
 * True when the server state of the chain of `send` shows it, or shows that it cannot confirm. `local` holds the
 * outputs of the other local sends, which the server does not show yet.
 */
function serverKnows(send: LocalSend, state: ChainState | undefined, local: ReadonlySet<string>): boolean {
  const txid = toHex(send.txid);
  const listed = new Map((state?.utxos ?? []).map((u) => [outputKey(send.chain, u.txid, u.vout), u]));
  if ((state?.utxos ?? []).some((u) => toHex(u.txid) === txid)) {
    return true;
  }
  return [...send.inputs].every((key) => {
    const u = listed.get(key);
    return u === undefined ? !local.has(key) : u.spentTxid.length > 0;
  });
}

function preview(built: L1Built): SendPreview {
  const outputs = built.preview.outputs;
  const changeSats = sum(outputs.filter((o) => o.change).map((o) => o.valueSats));
  const sentSats = sum(outputs.filter((o) => !o.change).map((o) => o.valueSats));
  return { feeSats: built.preview.feeSats, totalSats: sentSats + built.preview.feeSats, changeSats };
}

/** The preview of a sidechain send that spends the first of `coins` that pay `amountSats` and `feeSats`. */
function paidFrom(coins: { valueSats: bigint }[], amountSats: bigint, feeSats: bigint): SendPreview {
  const totalSats = amountSats + feeSats;
  let inSats = 0n;
  for (const c of coins) {
    if (inSats >= totalSats) {
      break;
    }
    inSats += c.valueSats;
  }
  return { feeSats, totalSats, changeSats: inSats - totalSats };
}

export interface BrowserWalletOptions {
  seeds: SeedSource;
  wallet: VaultWallet;
  /** Transport to the web API, from `webTransport`. */
  transport: Transport;
  /** The first wait before the wallet opens the Watch stream again after an error. Each more error doubles it. */
  reconnectMs?: number;
  /** Default: a search in a Web Worker. */
  powNonce?: PowNonce;
  /** The seal change outputs that a signed reveal spends. Coin selection takes them last. */
  revealHolds?: () => RevealHold[];
  /** Default: claims in memory. */
  claims?: ClaimStore;
  /** Default: sent messages in memory. */
  sent?: SentStore;
  /** Default: no sites. */
  sites?: () => SiteRecord[];
  /** Calls `listener` after each read of the vault, until the returned function runs. */
  onRefresh?: (listener: () => void) => () => void;
}

/** The change of seal `sealTxid` at the voter key, which a signed reveal spends. */
export interface RevealHold {
  sealTxid: Uint8Array;
  voterKeyIndex: number;
}

const newSite = (origin: string, accountNumber: number): SiteRecord => ({
  origin,
  accountNumber,
  l1Account: '',
  l1Count: 0,
  sidechainAddresses: [],
  sidechainCount: 0,
});

/** The address sequence of `site` on `chain`. Each slot of a sidechain has its own. */
const sequenceKey = (site: SiteRecord, chain: ConnectChain) =>
  chain === 'l1' ? `l1 ${site.accountNumber}` : `${chain} ${site.sidechainSlot} ${site.accountNumber}`;

const countOf = (site: SiteRecord, chain: ConnectChain) => (chain === 'l1' ? site.l1Count : site.sidechainCount);

const withCount = (site: SiteRecord, chain: ConnectChain, count: number): SiteRecord =>
  chain === 'l1' ? { ...site, l1Count: count } : { ...site, sidechainCount: count };

/** One address sequence of a site. */
interface SiteSequence {
  chain: ConnectChain;
  site: SiteRecord;
}

/** The one of `records` for `chain` at `slot`. They share their L1 data, and a new slot starts with no address. */
function atSlot(records: SiteRecord[], chain: ConnectChain, slot: number | undefined): SiteRecord | undefined {
  const [first] = records;
  if (first === undefined || chain === 'l1') {
    return first;
  }
  return (
    records.find((s) => s.sidechain === chain && s.sidechainSlot === slot) ?? {
      ...first,
      sidechain: chain,
      sidechainSlot: slot,
      sidechainAddresses: [],
      sidechainCount: 0,
    }
  );
}

/** The sequences of `site` on L1 and at each of `slots`, with no sidechain address. */
function sequencesOf(site: SiteRecord, slots: ReadonlyMap<PaymentSidechain, number>): SiteSequence[] {
  return [
    { chain: 'l1', site },
    ...[...slots].map(([sidechain, sidechainSlot]) => ({ chain: sidechain, site: { ...site, sidechain, sidechainSlot } })),
  ];
}

/** The public data of `site` on `chain`. It has the sidechain addresses only when they are not those of `from`. */
function siteUpdate(from: SiteRecord, site: SiteRecord, chain: ConnectChain): SiteUpdate {
  const { accountNumber, l1Account, l1Count, sidechainSlot, sidechainAddresses, sidechainCount } = site;
  if (chain === 'l1') {
    return { accountNumber, l1Account, l1Count };
  }
  const added = sidechainAddresses.length !== from.sidechainAddresses.length;
  return { accountNumber, l1Account, sidechain: chain, sidechainSlot, sidechainCount, ...(added && { sidechainAddresses }) };
}

/** Claims that live as long as the wallet object. */
function memoryClaims(): ClaimStore {
  let claims: Claim[] = [];
  return {
    list: () => claims,
    put: async (claim) => {
      claims = [...claims, claim];
    },
    remove: async (reservationTxid) => {
      claims = claims.filter((c) => c.reservationTxid !== reservationTxid);
    },
  };
}

/** Sent messages that live as long as the wallet object. */
function memorySent(): SentStore {
  let sent: SentMessage[] = [];
  return {
    list: () => sent,
    put: async (m) => {
      sent = [...sent, m];
    },
  };
}

/** A vault wallet of public mode. Keys stay in the browser; the server sees addresses and signed transactions. */
function sendPreview({ preview }: L1Built): L1SendPreview {
  return {
    feeSats: preview.feeSats,
    vsize: preview.vsize,
    inputs: preview.inputs.map((i) => ({ txid: txidHex(Chain.L1, i.txid), vout: i.vout, valueSats: i.valueSats })),
    outputs: preview.outputs.map((o) => ({ address: o.address, valueSats: o.valueSats, change: o.change })),
  };
}

/** The bytes of data, with a zero signature for a comment the seed has yet to sign. */
function draftBytes(data: L1Data): Uint8Array {
  return data.kind === 'bytes' ? data.bytes : encodeComment(data.parent, new Uint8Array(commentSignatureLen), data.tlvs);
}

export class BrowserWallet implements BrowserWalletApi {
  readonly kind = 'browser';
  private readonly chain;
  private readonly drivechain;
  private readonly batches;
  private readonly read;
  private readonly swaps;
  private readonly names;
  private readonly claimStore: ClaimStore;
  private readonly sentStore: SentStore;
  /** Reservation txids of lost claims, whose outputs the wallet spends again. */
  private readonly released = new Set<string>();
  private wallet: VaultWallet;
  private readonly counts: Record<Branch, number> = { receive: 0, change: 0, thunder: 0, truthcoin: 0, coinshift: 0, bitnames: 0 };
  private readonly addresses: Record<Branch, WalletAddress[]> = { receive: [], change: [], thunder: [], truthcoin: [], coinshift: [], bitnames: [] };
  private readonly byKey = new Map<string, WalletAddress>();
  /** By `sequenceKey`, in index order. */
  private readonly siteAddresses = new Map<string, WalletAddress[]>();
  /** True while the chain state misses a site address. */
  private sitesStale = false;
  private siteSync: Promise<void> = Promise.resolve();
  private stopRefresh: (() => void) | undefined;
  private readonly listeners = new Set<WalletListener>();
  private chains = new Map<Chain, ChainState>();
  private used = new Set<string>();
  /** Raw L1 transactions by display txid. A txid names one transaction, so entries never go stale. */
  private readonly rawTxs = new Map<string, Uint8Array>();
  /** The L1 height of each Truthcoin deposit by display txid, null for one older than the activity window. */
  private readonly depositHeights = new Map<string, number | null>();
  private pending: LocalSend[] = [];
  /** The least change of each Truthcoin spend of the wallet by txid hex, null for a spend that is no trade. */
  private readonly tradeChanges = new Map<string, bigint | null>();
  private closed = false;
  /** True while the wallet reopens the Watch stream with new addresses. */
  private reopening = false;
  private abort: AbortController | undefined;

  private constructor(private readonly options: BrowserWalletOptions) {
    this.chain = createClient(ChainService, options.transport);
    this.read = publicReadClient(options.transport);
    this.drivechain = this.read.drivechain;
    this.batches = addressBatches(this.chain, createClient(WatchService, options.transport));
    this.swaps = createClient(CoinshiftService, options.transport);
    this.names = createClient(BitNamesService, options.transport);
    this.claimStore = options.claims ?? memoryClaims();
    this.sentStore = options.sent ?? memorySent();
    this.wallet = options.wallet;
  }

  readonly connect: ConnectWallet = {
    siteKeys: (origin, sites) =>
      this.withSeed(async (seed) => {
        if (this.accountRecord(origin, 'l1') === undefined) {
          await this.openAccount(origin, sites, seed, await activePaymentSlots(this.options.transport));
        }
        return connectSiteKey(seed, origin);
      }),
    watchSites: () => this.syncSites(),
    signIn: (origin, text) => this.withSeed((seed) => connectSignIn(seed, origin, text)),
    proveAddress: async (origin, address, message) => {
      const given = this.givenL1(origin).find((a) => a.text === address);
      if (given?.site === undefined) {
        throw new Error('the wallet did not give this address to the site');
      }
      const { index, site } = given;
      return this.withSeed((seed) => signSiteMessageBip322(this.wallet.viewBytes, seed, site.origin, index, message));
    },
    gave: (origin, address) => this.givenL1(origin).some((a) => a.text === address),
    newAddress: (origin, chain, sites) => this.newAddress(origin, chain, sites),
    owns: (chain, address) => {
      const sites = this.allSiteAddresses(chain);
      if (chain !== 'l1') {
        let value: Uint8Array;
        try {
          value = parseSideAddress[chain](address.trim());
        } catch {
          return false;
        }
        return [...this.addresses[chain], ...sites].some((a) => toHex(a.value) === toHex(value));
      }
      const text = address.trim().toLowerCase();
      return [...this.addresses.receive, ...this.addresses.change, ...sites].some((a) => a.text.toLowerCase() === text);
    },
    activeSidechains: async () => (await this.drivechain.listSidechains({})).sidechains.map(({ title, slot }) => ({ title, slot })),
    previewSend: async (chain, to, amountSats, feeRateSatVb) => {
      if (chain === 'l1' || chain === 'thunder') {
        return this.previewSend(chain, to, amountSats, feeRateSatVb);
      }
      const recipient = parseSideAddress[chain](to);
      if (chain === 'bitnames') {
        const { coins } = await this.bitnamesCoins(amountSats + sideFeeSats);
        return paidFrom(coins, amountSats, sideFeeSats);
      }
      const { coins } = await this.truthcoinCoins();
      // The change address does not change the fee, and a wallet can have no Truthcoin address yet.
      return paidFrom(coins, amountSats, truthcoinTransferFee(coins, recipient, amountSats, truthcoinFeeRate, new Uint8Array(20)));
    },
    send: (chain, to, amountSats, feeRateSatVb) => {
      switch (chain) {
        case 'bitnames':
          return this.bitnames.send(to, amountSats, sideFeeSats);
        case 'truthcoin':
          return this.truthcoinSend(to, amountSats);
        default:
          return this.send(chain, to, amountSats, feeRateSatVb);
      }
    },
  };

  /** The L1 addresses that the wallet gave to `origin`. */
  private givenL1(origin: string): WalletAddress[] {
    return this.siteRecords()
      .filter((s) => s.origin === origin)
      .flatMap((s) => {
        const given = new Set(s.l1Given);
        return (this.siteAddresses.get(sequenceKey(s, 'l1')) ?? []).filter((a) => given.has(a.index));
      });
  }

  readonly coinshift: CoinshiftWallet = {
    addresses: () => this.addresses.coinshift.slice(0, this.counts.coinshift).map((a) => a.text),
    balance: async () => this.chainBalance(Chain.COINSHIFT, () => true),
    receiveAddress: async () => {
      await this.ensureCoinshift();
      return this.firstUnused('coinshift').text;
    },
    withdraw: async (l1Address, amountSats, feeSats, mainchainFeeSats) => {
      const needed = amountSats + feeSats + mainchainFeeSats;
      const { coins, keys } = this.coinshiftCoins(needed);
      const changeAddress = this.firstUnused('coinshift').value;
      const raw = await this.withSeed((seed) =>
        coinshiftWithdrawal(seed, this.network, coins, { mainchainAddress: l1Address, amountSats, feeSats, mainchainFeeSats, changeAddress }),
      );
      return this.broadcastCoinshift(raw, coins, keys, needed, changeAddress, feeSats);
    },
    createSwap: async (offer) => {
      const needed = offer.l2AmountSats + offer.feeSats;
      const { coins, keys } = this.coinshiftCoins(needed);
      const changeAddress = this.firstUnused('coinshift').value;
      const created = await this.withSeed((seed) =>
        coinshiftSwapCreate(seed, this.network, coins, {
          l1RecipientAddress: offer.l1RecipientAddress,
          l1AmountSats: offer.l1AmountSats,
          l2AmountSats: offer.l2AmountSats,
          requiredConfirmations: offer.requiredConfirmations || undefined,
          feeSats: offer.feeSats,
          changeAddress,
        }),
      );
      // The escrow output goes back to the creator, so only the change is a local output.
      const txid = await this.broadcastCoinshift(created.transaction, coins, keys, needed, changeAddress, offer.feeSats, 1);
      return { swapId: toHex(created.swapId), txid };
    },
    acceptSwap: async (swapId, feeSats) => {
      const { coins, keys } = this.coinshiftCoins(feeSats);
      const claimer = coins[0].address;
      const changeAddress = this.firstUnused('coinshift').value;
      const raw = await this.withSeed((seed) =>
        coinshiftSwapAccept(seed, coins, { swapId: fromHex(swapId), claimer, feeSats, changeAddress }),
      );
      const txid = await this.broadcastCoinshift(raw, coins, keys, feeSats, changeAddress, feeSats);
      return { txid, claimerAddress: coinshiftAddressText(claimer) };
    },
    paymentCommitment: (swapId, claimerAddress) =>
      toHex(coinshiftPaymentCommitment(fromHex(swapId), parseCoinshiftAddress(claimerAddress))),
    cancelSwap: async (swapId, feeSats) => {
      const swap = await this.serverSwap(swapId);
      const creator = this.addresses.coinshift.find((a) => toHex(a.value) === toHex(swap.creator));
      if (creator === undefined) {
        throw new Error('the swap creator is not an address of this wallet');
      }
      const escrow = escrowOf(swap);
      const refundAddress = this.firstUnused('coinshift').value;
      const raw = await this.withSeed((seed) =>
        coinshiftSwapCancel(seed, escrow, { swapId: swap.id, creatorAddressIndex: creator.index, feeSats, refundAddress }),
      );
      const valueSats = sum(escrow.map((e) => e.valueSats)) - feeSats;
      return this.broadcast(Chain.COINSHIFT, raw, [], [{ vout: 0, valueSats, address: refundAddress }], feeSats);
    },
    claimSwap: async (swapId, l1Txid, claimerAddress) => {
      const id = fromHex(swapId);
      const swap = await this.serverSwap(swapId);
      const claimer = this.addresses.coinshift.find((a) => a.text === claimerAddress);
      if (claimer === undefined) {
        throw new Error('the claimer is not an address of this wallet');
      }
      const proof = await this.swaps.getPaymentProof({ txid: fromHex(l1Txid).reverse() });
      const escrow = escrowOf(swap);
      const raw = await this.withSeed((seed) =>
        coinshiftSwapClaim(seed, escrow, {
          swapId: id,
          claimer: claimer.value,
          claimerAddressIndex: claimer.index,
          merkleBlock: proof.merkleBlock,
          rawTx: proof.rawTx,
        }),
      );
      const valueSats = sum(escrow.map((e) => e.valueSats));
      return this.broadcast(Chain.COINSHIFT, raw, [], [{ vout: 0, valueSats, address: claimer.value }], 0n);
    },
  };

  readonly bitnames: BitNamesWallet = {
    ownerHexes: () => new Set(this.addresses.bitnames.slice(0, this.counts.bitnames).map((a) => toHex(a.value))),
    balance: async () => this.chainBalance(Chain.BITNAMES, await this.bitnamesMature(), (u) => this.bitnamesHeld(u)),
    receiveAddress: async () => {
      await this.ensureBitnames();
      return this.firstUnused('bitnames').text;
    },
    names: () =>
      (this.chains.get(Chain.BITNAMES)?.utxos ?? []).flatMap((u) =>
        u.spentTxid.length === 0 && u.bitname?.kind.case === 'nameHash' && u.address
          ? [{ nameHash: toHex(u.bitname.kind.value), owner: toHex(u.address.value), confirmed: u.height !== undefined }]
          : [],
      ),
    claims: () => this.claimStore.list(),
    claim: async (name, feeSats, paymailFeeSats) => {
      await this.ensureBitnames();
      const owner = this.firstUnused('bitnames');
      const { coins, keys } = await this.bitnamesCoins(2n * feeSats);
      const claimed = await this.withSeed((seed) => bitnamesClaim(seed, coins, { name, keyIndex: owner.index, feeSats, paymailFeeSats }));
      const claim = {
        name,
        keyIndex: owner.index,
        reservationTxid: toHex(claimed.reservationTxid),
        registrationTxid: toHex(claimed.registrationTxid),
        registrationTx: claimed.registration,
        feeSats,
        reservedAt: Math.floor(Date.now() / 1000),
      };
      await this.claimStore.put(claim);
      const change = sum(coins.map((c) => c.valueSats)) - feeSats;
      try {
        await this.broadcast(Chain.BITNAMES, claimed.reservation, keys, [{ vout: 0, valueSats: change, address: owner.value }], feeSats);
      } catch (err) {
        await this.claimStore.remove(claim.reservationTxid);
        throw err;
      }
      await this.names.submitBitNameRegistration({ reservationTxid: claimed.reservationTxid, registrationTx: claimed.registration });
      return claim;
    },
    sendRegistration: async (claim) => {
      const txid = fromHex(claim.reservationTxid);
      const change = (this.chains.get(Chain.BITNAMES)?.utxos ?? []).find((u) => toHex(u.txid) === claim.reservationTxid && u.vout === 0);
      const owned =
        change?.address && change.valueSats > claim.feeSats
          ? [{ vout: 0, valueSats: change.valueSats - claim.feeSats, address: change.address.value }]
          : [];
      const inputs = [0, 1].map((vout) => outputKey(Chain.BITNAMES, txid, vout));
      await this.broadcast(Chain.BITNAMES, claim.registrationTx, inputs, owned, claim.feeSats);
    },
    release: (reservationTxid) => {
      if (this.released.has(reservationTxid)) {
        return;
      }
      this.released.add(reservationTxid);
      this.notify();
    },
    send: async (to, amountSats, feeSats, memo) => {
      const address = typeof to === 'string' ? parseBitnamesAddress(to.trim()) : to;
      const needed = amountSats + feeSats;
      await this.ensureBitnames();
      const { coins, keys } = await this.bitnamesCoins(needed);
      const changeAddress = this.firstUnused('bitnames').value;
      const raw = await this.withSeed((seed) =>
        bitnamesTransfer(seed, coins, [{ address, valueSats: amountSats, memo }], feeSats, changeAddress),
      );
      const owned = [
        ...(this.byKey.has(addressKey(Chain.BITNAMES, address)) ? [{ vout: 0, valueSats: amountSats, address }] : []),
        ...[this.sideChange(coins, needed, changeAddress, 1)].flatMap((c) => (c ? [c] : [])),
      ];
      return this.broadcast(Chain.BITNAMES, raw, keys, owned, feeSats);
    },
    update: async (nameHash, data, feeSats) => {
      const name = this.nameUtxo(nameHash);
      const a = this.ownAddress(name);
      const { coins, keys } = await this.bitnamesCoins(feeSats);
      const changeAddress = this.firstUnused('bitnames').value;
      const { encryptionKey, ...rest } = data;
      const raw = await this.withSeed((seed) =>
        bitnamesUpdate(
          seed,
          { outpoint: bitnamesOutPoint(name), address: a.value, keyIndex: a.index },
          coins,
          { ...rest, encryptionXpubkey: encryptionKey === 'own' ? { set: bitnamesEncryptionXpubkey(seed, a.index) } : encryptionKey },
          feeSats,
          changeAddress,
        ),
      );
      const change = this.sideChange(coins, feeSats, changeAddress, 1);
      return this.broadcast(Chain.BITNAMES, raw, [outputKey(Chain.BITNAMES, name.txid, name.vout), ...keys], change ? [change] : [], feeSats);
    },
    withdraw: async (l1Address, amountSats, feeSats, mainchainFeeSats) => {
      const needed = amountSats + feeSats + mainchainFeeSats;
      await this.ensureBitnames();
      const { coins, keys } = await this.bitnamesCoins(needed);
      const changeAddress = this.firstUnused('bitnames').value;
      const raw = await this.withSeed((seed) =>
        bitnamesWithdrawal(seed, this.network, coins, { mainchainAddress: l1Address, amountSats, feeSats, mainchainFeeSats, changeAddress }),
      );
      const change = this.sideChange(coins, needed, changeAddress, 1);
      return this.broadcast(Chain.BITNAMES, raw, keys, change ? [change] : [], feeSats);
    },
    decrypt: (ownerHex, memo) => {
      const owner = this.byKey.get(addressKey(Chain.BITNAMES, fromHex(ownerHex)));
      const secret = owner && owner.site === undefined ? this.wallet.view.bitnamesMessageKeys[owner.index] : undefined;
      if (secret === undefined) {
        return undefined;
      }
      try {
        return new TextDecoder('utf-8', { fatal: true }).decode(bitnamesDecryptWith(secret, memo));
      } catch {
        return undefined;
      }
    },
    sendMessage: async (m) => {
      const name = this.nameUtxo(m.from.nameHash);
      const signer = this.ownAddress(name);
      const needed = m.amountSats + m.feeSats;
      const { coins, keys } = await this.bitnamesCoins(needed, (a) => a.site === undefined);
      const changeAddress = this.firstUnused('bitnames').value;
      const payload = messagePayload(m.from.nameHash, m.to.nameHash, m.text);
      const need = [signer.index, ...coins.map((c) => c.keyIndex)];
      const raw = await this.options.seeds.withChatKeys(this.wallet.id, { need, derive: this.chatKeyIndexes() }, (signingKeys) => {
        const auth = bitnamesSignMessageWithKeys(signingKeys, signer.index, signedText(payload));
        const envelope = encodeEnvelope({ ...payload, key: auth.verifying_key, signature: auth.signature, name: m.from.name });
        const memo = bitnamesEncrypt(m.to.encryptionKey, new TextEncoder().encode(envelope));
        return bitnamesTransferWithKeys(signingKeys, coins, [{ address: m.to.owner, valueSats: m.amountSats, memo }], m.feeSats, changeAddress);
      });
      const owned = [
        ...(this.byKey.has(addressKey(Chain.BITNAMES, m.to.owner)) ? [{ vout: 0, valueSats: m.amountSats, address: m.to.owner }] : []),
        ...[this.sideChange(coins, needed, changeAddress, 1)].flatMap((c) => (c ? [c] : [])),
      ];
      const txid = await this.broadcast(Chain.BITNAMES, raw, keys, owned, m.feeSats);
      const sent = { txid, recipient: m.to.name, text: m.text, amountSats: m.amountSats, sentAt: Math.floor(Date.now() / 1000) };
      await this.sentStore.put(sent);
      return sent;
    },
    sentMessages: () => this.sentStore.list(),
    confirmedTxids: async () => {
      const addresses = this.request().filter((a) => a.chain === Chain.BITNAMES);
      const out = new Set<string>();
      let pageToken = '';
      do {
        const res = await this.chain.listTransactions({ addresses, pageToken, limit: 500 });
        for (const tx of res.transactions) {
          if (tx.height !== undefined) {
            out.add(toHex(tx.txid));
          }
        }
        pageToken = res.nextPageToken;
      } while (pageToken !== '');
      return out;
    },
  };

  /** Key indexes of the BitNames coins of the wallet and of the next change addresses. Chat sends sign with them. */
  private chatKeyIndexes(): number[] {
    const held = this.spendable(Chain.BITNAMES)
      .map((u) => this.ownAddress(u))
      .filter((a) => a.site === undefined)
      .map((a) => a.index);
    const next = this.firstUnused('bitnames').index;
    const ahead = Array.from({ length: chatChangeLookahead }, (_, i) => next + i).filter((i) => i < this.counts.bitnames);
    return [...new Set([...held, ...ahead])];
  }

  private nameUtxo(nameHash: string): Utxo {
    const name = this.spendable(Chain.BITNAMES).find((u) => u.bitname?.kind.case === 'nameHash' && toHex(u.bitname.kind.value) === nameHash);
    if (name === undefined) {
      throw new Error('the name is not in this wallet');
    }
    if (this.ownAddress(name).site !== undefined) {
      throw new Error('the name is at an address that the wallet gave to a site');
    }
    return name;
  }

  /** Scans the addresses of the wallet and starts to watch them. Call close when done. */
  static async open(options: BrowserWalletOptions): Promise<BrowserWallet> {
    await loadWalletCore();
    const wallet = new BrowserWallet(options);
    wallet.addSiteAddresses();
    await wallet.scan();
    wallet.sitesStale = false;
    const sync = () => {
      wallet.syncSites().catch((err: unknown) => wallet.notify(err instanceof Error ? err : new Error(String(err))));
    };
    wallet.stopRefresh = options.onRefresh?.(sync);
    sync();
    void wallet.watch();
    return wallet;
  }

  get network(): WalletNetwork {
    return this.wallet.view.network as WalletNetwork;
  }

  tipHeight(chain: ChainId): number {
    return this.chains.get(toChain(chain))?.tip?.height ?? 0;
  }

  utxos(chain: ChainId): WalletUtxo[] {
    const c = toChain(chain);
    return this.withLocalChange(c).map((u) => {
      const a = this.ownAddress(u);
      return {
        txid: txidHex(c, u.txid),
        vout: u.vout,
        address: a.text,
        valueSats: u.valueSats,
        blockHeight: u.height,
        change: a.branch === 'change',
        spent: u.spentTxid.length > 0 || this.locallySpent(c).has(outputKey(c, u.txid, u.vout)),
      };
    });
  }

  l1Addresses(): { address: string; change: boolean; index: number; site?: string }[] {
    const own = (['receive', 'change'] as const).flatMap((branch) => this.addresses[branch].slice(0, this.counts[branch]));
    return [...own, ...this.allSiteAddresses('l1')].map((a) => ({
      address: a.text,
      change: a.branch === 'change',
      index: a.index,
      site: a.site?.origin,
    }));
  }

  thunderAddresses(): string[] {
    return [...this.addresses.thunder.slice(0, this.counts.thunder), ...this.allSiteAddresses('thunder')].map((a) => a.text);
  }

  solanaAddress(): string | undefined {
    const address = this.wallet.view.solanaAddress;
    return address.length > 0 ? solanaAddressText(address) : undefined;
  }

  async addSolanaAddress(): Promise<void> {
    this.wallet = await this.options.seeds.addSolanaAddress(this.wallet.id);
  }

  solanaSign(message: Uint8Array): Promise<Uint8Array> {
    return this.withSeed((seed) => solanaSign(seed, message));
  }

  truthcoinAddresses(): string[] {
    return this.addresses.truthcoin.slice(0, this.counts.truthcoin).map((a) => a.text);
  }

  truthcoinKeyIndex(address: string): number | undefined {
    return this.addresses.truthcoin.find((a) => a.text === address)?.index;
  }

  async truthcoinVoterAddress(): Promise<string> {
    await this.ensureTruthcoin();
    return this.addresses.truthcoin[truthcoinVoterIndex].text;
  }

  async truthcoinReceiveAddress(): Promise<string> {
    await this.ensureTruthcoin();
    return this.firstUnused('truthcoin').text;
  }

  async truthcoinBalance(): Promise<WalletBalance> {
    const b = this.chainBalance(Chain.TRUTHCOIN, await this.truthcoinMature());
    return { ...b, pendingSats: b.pendingSats + (await this.unsettledTradeChangeSats()) };
  }

  /** The least change of the own Truthcoin trades that no block settled. A trade has no outputs until its block. */
  private async unsettledTradeChangeSats(): Promise<bigint> {
    const local = new Map(
      this.pending.filter((p) => p.chain === Chain.TRUTHCOIN).flatMap((p) => [...p.inputs].map((key) => [key, toHex(p.txid)] as const)),
    );
    const spenders = new Map<string, TruthcoinSpentCoin[]>();
    for (const u of this.withLocalChange(Chain.TRUTHCOIN)) {
      const txid = u.spentTxid.length > 0 ? toHex(u.spentTxid) : local.get(outputKey(Chain.TRUTHCOIN, u.txid, u.vout));
      if (txid !== undefined) {
        spenders.set(txid, [...(spenders.get(txid) ?? []), { address: this.ownAddress(u).value, valueSats: u.valueSats }]);
      }
    }
    let sats = 0n;
    for (const [txid, coins] of spenders) {
      if (!this.tradeChanges.has(txid)) {
        const { transactionJson } = await this.read.truthcoin.getTransaction({ txid });
        if (transactionJson === 'null') {
          continue;
        }
        this.tradeChanges.set(txid, truthcoinTradeChange(transactionJson, coins) ?? null);
      }
      sats += this.tradeChanges.get(txid) ?? 0n;
    }
    return sats;
  }

  async truthcoinSend(to: string, amountSats: bigint, feeRate = truthcoinFeeRate): Promise<string> {
    const recipient = parseTruthcoinAddress(to);
    return this.signTruthcoin((seed, coins, change) =>
      truthcoinTransfer(seed, coins, [{ address: recipient, valueSats: amountSats }], feeRate, change),
    );
  }

  async truthcoinWithdraw(l1Address: string, amountSats: bigint, mainchainFeeSats: bigint, feeRate = truthcoinFeeRate): Promise<string> {
    return this.signTruthcoin((seed, coins, changeAddress) =>
      truthcoinWithdrawal(seed, this.network, coins, { mainchainAddress: l1Address, amountSats, mainchainFeeSats, feeRate, changeAddress }),
    );
  }

  async truthcoinTrade(request: TruthcoinTradeRequest): Promise<string> {
    await this.ensureTruthcoin();
    const coins = await this.truthcoinCoins();
    const seller = request.seller === undefined ? undefined : this.truthcoinAddress(request.seller);
    if (seller === undefined && coins.coins.length === 0) {
      throw new InsufficientFunds(request.maxCostSats, 0n);
    }
    const { count } = await this.read.truthcoin.getBlockCount({});
    const own = coins.coins.find((c) => c.siteOrigin === undefined);
    const trader = seller ?? (own ? this.ownAddressOf(own.address) : this.firstUnused('truthcoin'));
    const trade = {
      marketId: fromHex(request.marketId),
      legs: [{ outcomeIndex: request.outcomeIndex, shares: request.shares }],
      trader: trader.value,
      maxCost: request.maxCostSats,
      prevBlockHash: tradePrevBlockHash(this.chains.get(Chain.TRUTHCOIN)?.tip, Number(count)),
    };
    const txPowNonce = request.pow ? await (this.options.powNonce ?? workerPowNonce)(trade, request.pow) : undefined;
    if (request.maxCostSats <= 0n) {
      return this.signTruthcoin(
        (seed, utxos) => truthcoinTrade(seed, utxos, { ...trade, txPowNonce }, seller?.index),
        coins,
      );
    }
    const change = this.firstUnused('truthcoin').value;
    const buy = await this.options.seeds.withSeed(this.wallet.id, (seed) =>
      truthcoinBuy(seed, coins.coins, { ...trade, txPowNonce }, trader.index, truthcoinFeeRate, change),
    );
    if ('coin' in buy) {
      return this.broadcastTruthcoin(buy.trade, [coins.keys[buy.coin]]);
    }
    const split = await this.broadcastTruthcoin(buy.split, coins.keys);
    return this.broadcastTruthcoin(buy.trade, [outputKey(Chain.TRUTHCOIN, fromHex(split), 0)]);
  }

  async truthcoinBuyMinerFeeSats(request: TruthcoinTradeRequest): Promise<bigint> {
    const { coins } = await this.truthcoinCoins();
    const trade: TruthcoinTrade = {
      marketId: fromHex(request.marketId),
      legs: [{ outcomeIndex: request.outcomeIndex, shares: request.shares }],
      trader: new Uint8Array(20),
      maxCost: request.maxCostSats,
      prevBlockHash: new Uint8Array(32),
      txPowNonce: request.pow ? 0n : undefined,
    };
    try {
      const fees = truthcoinBuyFees(coins, trade, truthcoinFeeRate);
      return fees.tradeFeeSats + fees.splitFeeSats;
    } catch (err) {
      if (err instanceof InsufficientFunds) {
        return err.neededSats - request.maxCostSats;
      }
      throw err;
    }
  }

  async truthcoinSealBallot(request: TruthcoinBallotRequest, keep: (salt: Uint8Array) => Promise<void>): Promise<TruthcoinSealed> {
    await this.ensureTruthcoin();
    const voter = this.truthcoinAddress(request.voter ?? this.addresses.truthcoin[truthcoinVoterIndex].text);
    const ballot: TruthcoinBallot = { voterKeyIndex: voter.index, votingPeriod: request.votingPeriod, votes: request.votes };
    const coins = await this.truthcoinCoins();
    return this.options.seeds.withSeed(this.wallet.id, async (seed) => {
      const sealed = splitSigned(truthcoinSealBallot(seed, coins.coins, ballot, truthcoinFeeRate), 'salt');
      await keep(sealed.value);
      const txid = await this.broadcastTruthcoin(sealed.transaction, coins.keys);
      const change = txValueOutputs(sealed.transaction).find((o) => o.address === voter.text);
      let revealTx: Uint8Array | undefined;
      if (change !== undefined) {
        const utxo: TruthcoinUtxo = {
          outpoint: { regular: { txid: fromHex(txid), vout: change.vout } },
          address: voter.value,
          valueSats: change.valueSats,
          keyIndex: voter.index,
        };
        try {
          revealTx = truthcoinRevealBallot(seed, [utxo], ballot, sealed.value, truthcoinFeeRate);
        } catch (err) {
          if (!(err instanceof InsufficientFunds)) {
            throw err;
          }
        }
      }
      return { txid, ballot, salt: sealed.value, revealTx };
    });
  }

  async truthcoinRevealBallot(ballot: TruthcoinBallot, salt: Uint8Array): Promise<string> {
    return this.signTruthcoin((seed, coins) => truthcoinRevealBallot(seed, coins, ballot, salt, truthcoinFeeRate));
  }

  async truthcoinBroadcast(raw: Uint8Array): Promise<string> {
    return this.broadcastTruthcoin(raw, []);
  }

  async truthcoinTransferVotecoin(dest: string, amount: bigint, sender?: string): Promise<string> {
    await this.ensureTruthcoin();
    const from = this.truthcoinAddress(sender ?? this.addresses.truthcoin[truthcoinVoterIndex].text);
    const to = parseTruthcoinAddress(dest);
    return this.signTruthcoin((seed, coins) =>
      truthcoinTransferVotecoin(seed, coins, { senderKeyIndex: from.index, dest: to, amount }, truthcoinFeeRate),
    );
  }

  async truthcoinAmplifyBeta(marketId: string, amountSats: bigint, marketAuthor: string): Promise<string> {
    await this.ensureTruthcoin();
    const author = this.truthcoinAddress(marketAuthor);
    const { coins, keys } = await this.truthcoinCoins();
    const other = (i: number) => Number(toHex(coins[i].address) !== toHex(author.value));
    const order = coins.map((_, i) => i).sort((a, b) => other(a) - other(b));
    return this.signTruthcoin(
      (seed, utxos) => truthcoinAmplifyBeta(seed, utxos, { marketId: fromHex(marketId), amountSats, marketAuthor: author.value }),
      { coins: order.map((i) => coins[i]), keys: order.map((i) => keys[i]) },
    );
  }

  truthcoinTip(): { height: number; hash: Uint8Array } | undefined {
    return this.chains.get(Chain.TRUTHCOIN)?.tip;
  }

  async feeRate(targetBlocks = defaultFeeTarget): Promise<number> {
    const estimates = (await this.chain.getFeeEstimates({})).estimates.sort((a, b) => a.targetBlocks - b.targetBlocks);
    const estimate = estimates.find((e) => e.targetBlocks >= targetBlocks) ?? estimates.at(-1);
    if (estimate === undefined) {
      throw new Error('the server has no fee estimates');
    }
    return Math.max(minFeeRate, estimate.satPerVbyte);
  }

  async previewL1(request: L1SendRequest): Promise<L1SendPreview> {
    return sendPreview(this.buildRequest(request, await this.depositsOf(request)));
  }

  async sendL1(request: L1SendRequest): Promise<string> {
    return this.signAndBroadcast(this.buildRequest(request, await this.depositsOf(request)));
  }

  async previewL1Data(data: L1Data, fee: L1Fee): Promise<L1SendPreview> {
    return sendPreview(this.buildData(this.l1Coins(), draftBytes(data), fee));
  }

  async sendL1Data(data: L1Data, fee: L1Fee): Promise<string> {
    const draft = this.buildData(this.l1Coins(), draftBytes(data), fee);
    if (data.kind === 'bytes') {
      return this.signAndBroadcast(draft);
    }
    // The signature does not change the size, so the signed send spends the coins of the draft.
    const chosen = new Set(draft.preview.inputs.map((i) => `${toHex(i.txid)}:${i.vout}`));
    const coins = this.l1Coins().filter((c) => chosen.has(`${toHex(c.txid)}:${c.vout}`));
    const prev = await this.prevTxs(draft);
    const { built, raw } = await this.options.seeds.withSeed(this.wallet.id, (seed) => {
      const signed = encodeComment(data.parent, coinNewsSignComment(seed, data.parent, data.tlvs), data.tlvs);
      const built = this.buildData(coins, signed, fee);
      return { built, raw: signL1(built.psbt, seed, prev) };
    });
    return this.broadcastL1(built, raw);
  }

  private buildData(coins: L1Utxo[], bytes: Uint8Array, fee: L1Fee): L1Built {
    return buildL1Data(this.wallet.viewBytes, coins, bytes, fee, this.firstUnused('change').index);
  }

  async deposits(l1Txs?: WalletTx[]): Promise<WalletDeposit[]> {
    const sends = (l1Txs ?? (await this.transactions('l1'))).filter((tx) => tx.amountSats < 0n);
    const missing = sends.map((tx) => tx.txid).filter((txid) => !this.rawTxs.has(txid));
    for (let i = 0; i < missing.length; i += maxTxids) {
      const txids = missing.slice(i, i + maxTxids).map((txid) => fromHex(txid).reverse());
      for (const t of (await this.chain.getTransactions({ chain: Chain.L1, txids })).transactions) {
        this.rawTxs.set(txidHex(Chain.L1, t.txid), t.raw);
      }
    }
    const out: WalletDeposit[] = [];
    for (const tx of sends) {
      const raw = this.rawTxs.get(tx.txid);
      if (raw === undefined) {
        throw new Error('the server did not return a transaction of the wallet');
      }
      const deposit = parseDeposit(raw);
      if (deposit) {
        out.push({ txid: tx.txid, ...deposit, feeSats: tx.feeSats ?? 0n, blockHeight: tx.blockHeight, time: tx.time });
      }
    }
    return out.sort((a, b) => (b.time ?? Number.POSITIVE_INFINITY) - (a.time ?? Number.POSITIVE_INFINITY));
  }

  subscribe(listener: WalletListener): () => void {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  }

  /** Stops the Watch stream. */
  close(): void {
    this.closed = true;
    this.stopRefresh?.();
    this.abort?.abort();
  }

  isUnlocked(): boolean {
    return true;
  }

  /**
   * Coins that no transaction spends. Like Bitcoin Core, the change of an own unconfirmed send counts as confirmed, and
   * pending holds unconfirmed receives from others.
   */
  async balance(chain: ChainId): Promise<WalletBalance> {
    const c = toChain(chain);
    return this.chainBalance(c, c === Chain.THUNDER ? await this.thunderMature() : () => true);
  }

  private chainBalance(c: Chain, mature: (u: Utxo) => boolean, held: (u: Utxo) => boolean = () => false): WalletBalance {
    const spent = this.locallySpent(c);
    const own = new Set([
      ...(this.chains.get(c)?.utxos ?? []).filter((u) => u.spentTxid.length > 0).map((u) => toHex(u.spentTxid)),
      ...this.pending.filter((p) => p.chain === c).map((p) => toHex(p.txid)),
    ]);
    let confirmedSats = 0n;
    let pendingSats = 0n;
    let maturingSats = 0n;
    for (const u of this.withLocalChange(c)) {
      if (u.spentTxid.length > 0 || u.swapId.length > 0 || held(u) || spent.has(outputKey(c, u.txid, u.vout))) {
        continue;
      }
      if (!mature(u)) {
        maturingSats += u.valueSats;
      } else if (u.height !== undefined || own.has(toHex(u.txid))) {
        confirmedSats += u.valueSats;
      } else {
        pendingSats += u.valueSats;
      }
    }
    return { confirmedSats, pendingSats, maturingSats };
  }

  async coins(chain: 'thunder'): Promise<ChainCoin[]> {
    const mature = await this.thunderMature();
    return this.spendable(toChain(chain)).map((u) => ({
      outpoint: `${txidHex(toChain(chain), u.txid)}:${u.vout}`,
      address: this.ownAddress(u).text,
      valueSats: u.valueSats,
      origin: coinOrigins[u.thunderOutpoint?.kind.case ?? 'regular'],
      kind: 'value',
      confirmed: u.height !== undefined,
      spendable: mature(u),
    }));
  }

  async transactions(chain: ChainId): Promise<WalletTx[]> {
    const addresses = this.request().filter((a) => a.chain === toChain(chain));
    if (addresses.length === 0) {
      return [];
    }
    const out: WalletTx[] = [];
    for (const tx of await this.batches.transactions(addresses)) {
      out.push({
        txid: txidHex(tx.chain, tx.txid),
        chain: chainId(tx.chain),
        amountSats: tx.netSats,
        feeSats: tx.feeSats,
        blockHeight: tx.height,
        time: tx.time ? Number(tx.time.seconds) : undefined,
        confirmed: tx.height !== undefined,
      });
    }
    const listed = new Set(out.map((tx) => tx.txid));
    const local = this.pending
      .filter((p) => p.chain === toChain(chain) && !listed.has(p.tx.txid))
      .map((p) => ({ ...p.tx, chain }));
    return [...local.reverse(), ...out];
  }

  async receiveAddress(chain: ChainId): Promise<string> {
    return this.firstUnused(chain === 'thunder' ? 'thunder' : 'receive').text;
  }

  async previewSend(chain: ChainId, to: string, amountSats: bigint, feeRateSatVb?: number): Promise<SendPreview> {
    if (chain === 'thunder') {
      const { coins } = await this.thunderCoins(amountSats + sideFeeSats);
      return paidFrom(coins, amountSats, sideFeeSats);
    }
    return preview(await this.buildSend(to, amountSats, feeRateSatVb));
  }

  async send(chain: ChainId, to: string, amountSats: bigint, feeRateSatVb?: number): Promise<string> {
    if (chain === 'thunder') {
      const recipient = parseThunderAddress(to);
      const { coins, keys } = await this.thunderCoins(amountSats + sideFeeSats);
      const change = this.firstUnused('thunder').value;
      const raw = await this.options.seeds.withSeed(this.wallet.id, (seed) =>
        thunderTransfer(seed, coins, [{ address: recipient, valueSats: amountSats }], sideFeeSats, change),
      );
      const back = this.sideChange(coins, amountSats + sideFeeSats, change, 1);
      return this.broadcast(Chain.THUNDER, raw, keys, back ? [back] : [], sideFeeSats);
    }
    return this.signAndBroadcast(await this.buildSend(to, amountSats, feeRateSatVb));
  }

  async previewDeposit(slot: number, sidechainAddress: string, amountSats: bigint, feeRateSatVb?: number): Promise<SendPreview> {
    return preview(await this.buildDeposit(slot, sidechainAddress, amountSats, feeRateSatVb));
  }

  async depositToSidechain(slot: number, sidechainAddress: string, amountSats: bigint, feeRateSatVb?: number): Promise<string> {
    return this.signAndBroadcast(await this.buildDeposit(slot, sidechainAddress, amountSats, feeRateSatVb));
  }

  async withdrawFromSidechain(
    _chain: 'thunder',
    l1Address: string,
    amountSats: bigint,
    feeSats: bigint,
    mainchainFeeSats: bigint,
  ): Promise<string> {
    const { coins, keys } = await this.thunderCoins(amountSats + feeSats + mainchainFeeSats);
    const changeAddress = this.firstUnused('thunder').value;
    const change = this.sideChange(coins, amountSats + feeSats + mainchainFeeSats, changeAddress, 1);
    const raw = await this.options.seeds.withSeed(this.wallet.id, (seed) =>
      thunderWithdrawal(seed, this.network, coins, {
        mainchainAddress: l1Address,
        amountSats,
        feeSats,
        mainchainFeeSats,
        changeAddress,
      }),
    );
    return this.broadcast(Chain.THUNDER, raw, keys, change ? [change] : [], feeSats);
  }

  async signMessage(chain: ChainId, address: string, message: string): Promise<string> {
    if (chain === 'thunder') {
      throw new Error('the browser wallet signs messages with L1 addresses only');
    }
    const text = address.trim();
    const own = [...this.addresses.receive, ...this.addresses.change].find((a) => a.text === text);
    if (own === undefined) {
      throw new Error('the address is not in this wallet');
    }
    return this.options.seeds.withSeed(this.wallet.id, (seed) =>
      signMessage(this.wallet.viewBytes, seed, own.branch === 'change', own.index, message),
    );
  }

  /** The addresses of the watched window, as the web API takes them. */
  private request(): Address[] {
    const own = branches.flatMap((b) => this.addresses[b].slice(0, this.counts[b]));
    return [...own, ...this.allSiteAddresses()].map((a) =>
      create(AddressSchema, { chain: chainOf(a.branch), value: a.value }),
    );
  }

  /** Grows each branch to `gapLimit` unused addresses after its last used one. Returns true if one grew. */
  private grow(): boolean {
    let grew = false;
    for (const branch of branches) {
      const list = this.addresses[branch];
      let lastUsed = -1;
      for (let i = 0; i < this.counts[branch]; i++) {
        if (this.used.has(addressKey(chainOf(branch), list[i].value))) {
          lastUsed = i;
        }
      }
      const max = this.viewAddresses(branch)?.length ?? Number.POSITIVE_INFINITY;
      const want = Math.min(max, lastUsed + 1 + gapLimit);
      if (want > this.counts[branch]) {
        this.derive(branch, want);
        this.counts[branch] = want;
        grew = true;
      }
    }
    return grew;
  }

  private derive(branch: Branch, count: number): void {
    const list = this.addresses[branch];
    const start = list.length;
    if (count <= start) {
      return;
    }
    const fixed = this.viewAddresses(branch);
    const made: WalletAddress[] =
      fixed !== undefined && branch !== 'receive' && branch !== 'change'
        ? fixed.slice(start, count).map((value, i) => ({ branch, index: start + i, value, text: sideAddressText[branch](value) }))
        : l1Addresses(this.wallet.viewBytes, branch === 'change', start, count - start).map((a) => ({
            branch,
            index: a.index,
            value: a.scriptPubkey,
            text: a.address,
          }));
    for (const a of made) {
      list.push(a);
      this.byKey.set(addressKey(chainOf(branch), a.value), a);
    }
  }

  /** The sidechain addresses that the view holds, or undefined for an L1 branch. */
  private viewAddresses(branch: Branch): Uint8Array[] | undefined {
    switch (branch) {
      case 'thunder':
        return this.wallet.view.thunderAddresses;
      case 'truthcoin':
        return this.wallet.view.truthcoinAddresses;
      case 'coinshift':
        return this.wallet.view.coinshiftAddresses;
      case 'bitnames':
        return this.wallet.view.bitnamesAddresses;
      default:
        return undefined;
    }
  }

  /** Adds the Truthcoin addresses to a wallet made before them, then watches them. */
  private async ensureTruthcoin(): Promise<void> {
    if (this.wallet.view.truthcoinAddresses.length > 0) {
      return;
    }
    this.wallet = await this.options.seeds.addTruthcoinAddresses(this.wallet.id);
    await this.scan();
    this.reopening = true;
    this.abort?.abort();
  }

  private truthcoinAddress(text: string): WalletAddress {
    const a = this.addresses.truthcoin.find((t) => t.text === text);
    if (a === undefined) {
      throw new Error('the address is not a Truthcoin address of this wallet');
    }
    return a;
  }

  private ownAddressOf(value: Uint8Array): WalletAddress {
    const a = this.byKey.get(addressKey(Chain.TRUTHCOIN, value));
    if (a === undefined) {
      throw new Error('a coin is not at a wallet address');
    }
    return a;
  }

  private setState(state: WalletState | undefined): void {
    this.chains = new Map((state?.chains ?? []).map((c) => [c.chain, c]));
    this.used = new Set();
    for (const c of this.chains.values()) {
      this.addUsed(c);
    }
  }

  private addUsed(state: ChainState): void {
    for (const a of state.usedAddresses) {
      this.used.add(addressKey(a.chain, a.value));
    }
  }

  private async scan(): Promise<void> {
    this.grow();
    do {
      this.setState(await this.batches.getWalletState(this.request()));
    } while (this.grow());
  }

  private apply(event: WatchEvent): void {
    const e = event.event;
    switch (e.case) {
      case 'state':
        this.setState(e.value);
        break;
      case 'tx':
        if (e.value.removed && e.value.transaction) {
          const gone = toHex(e.value.transaction.txid);
          this.pending = this.pending.filter((p) => toHex(p.txid) !== gone);
        }
        if (e.value.chainState) {
          this.chains.set(e.value.chainState.chain, e.value.chainState);
          this.addUsed(e.value.chainState);
        }
        break;
      case 'tip': {
        const state = this.chains.get(e.value.chain);
        if (state) {
          state.tip = e.value.tip;
        }
        break;
      }
    }
    this.dropSeenSends();
  }

  private dropSeenSends(): void {
    let count: number;
    do {
      count = this.pending.length;
      const local = localOutputs(this.pending);
      this.pending = this.pending.filter((p) => !serverKnows(p, this.chains.get(p.chain), local));
    } while (this.pending.length !== count);
  }

  private locallySpent(chain: Chain): Set<string> {
    return new Set(this.pending.filter((p) => p.chain === chain).flatMap((p) => [...p.inputs]));
  }

  /** The server outputs of chain and the change of the local sends. */
  private withLocalChange(chain: Chain): Utxo[] {
    const owned = this.pending.flatMap((p) => (p.chain === chain ? p.owned : []));
    return [...(this.chains.get(chain)?.utxos ?? []), ...owned];
  }

  private notify(err?: Error): void {
    for (const listener of this.listeners) {
      listener(err);
    }
  }

  private async watch(): Promise<void> {
    const firstWait = this.options.reconnectMs ?? 2000;
    let wait = firstWait;
    while (!this.closed) {
      const controller = new AbortController();
      this.abort = controller;
      let grew = false;
      try {
        for await (const event of this.batches.watch(this.request(), controller.signal)) {
          wait = firstWait;
          this.apply(event);
          grew = this.grow();
          this.notify();
          if (grew) {
            break;
          }
        }
        controller.abort();
      } catch (err) {
        if (this.closed) {
          return;
        }
        if (this.reopening) {
          this.reopening = false;
          continue;
        }
        this.notify(err instanceof Error ? err : new Error(String(err)));
      }
      if (!grew && !this.closed) {
        await new Promise((resolve) => setTimeout(resolve, wait));
        wait = Math.min(wait * 2, maxReconnectMs);
      }
    }
  }

  /** True for an address on `chain` with no output and no local change. */
  private unusedOn(chain: Chain): (a: WalletAddress) => boolean {
    const changed = new Set(
      this.pending.flatMap((p) => p.owned.flatMap((u) => (u.address ? [addressKey(u.address.chain, u.address.value)] : []))),
    );
    return (a) => !this.used.has(addressKey(chain, a.value)) && !changed.has(addressKey(chain, a.value));
  }

  private siteRecords(): SiteRecord[] {
    return this.options.sites?.() ?? [];
  }

  /** The payment account of `origin`, with its addresses on `chain` at `slot`. A claim with no stored keys gives no account. */
  private accountRecord(origin: string, chain: ConnectChain, slot?: number): SiteRecord | undefined {
    const held = this.siteRecords().filter((s) => s.origin === origin && s.l1Account !== '');
    const accountNumber = Math.min(...held.map((s) => s.accountNumber));
    return atSlot(held.filter((s) => s.accountNumber === accountNumber), chain, slot);
  }

  /** The site addresses, on `chain` if set. */
  private allSiteAddresses(chain?: ConnectChain): WalletAddress[] {
    return [...this.siteAddresses.values()].flat().filter((a) => chain === undefined || chainOf(a.branch) === toChain(chain));
  }

  /** Addresses `start..start + count` of a site. A sidechain gives only those that `site` holds. */
  private deriveSite(site: SiteRecord, chain: ConnectChain, start: number, count: number): WalletAddress[] {
    const tag = { origin: paymentAccount(site.accountNumber), account: site.l1Account };
    if (chain !== 'l1') {
      const slotTag = { ...tag, slot: site.sidechainSlot };
      return site.sidechainAddresses
        .slice(start, start + count)
        .map((value, i) => ({ branch: chain, index: start + i, value, text: sideAddressText[chain](value), site: slotTag }));
    }
    return connectL1Addresses(this.wallet.viewBytes, tag.origin, site.l1Account, start, count).map((a) => ({
      branch: 'receive',
      index: a.index,
      value: a.scriptPubkey,
      text: a.address,
      site: tag,
    }));
  }

  /** Adds the site addresses that the vault has and the wallet does not. */
  private addSiteAddresses(): void {
    for (const site of this.siteRecords()) {
      for (const chain of site.sidechain === undefined ? (['l1'] as const) : (['l1', site.sidechain] as const)) {
        const count = countOf(site, chain);
        const held = this.siteAddresses.get(sequenceKey(site, chain)) ?? [];
        this.siteAddresses.set(sequenceKey(site, chain), held);
        const start = held.length;
        if (count <= start) {
          continue;
        }
        for (const a of this.deriveSite(site, chain, start, count - start)) {
          held.push(a);
          this.byKey.set(addressKey(toChain(chain), a.value), a);
        }
        this.sitesStale = true;
      }
    }
  }

  /** Watches the site addresses that the vault has and the wallet does not. */
  private syncSites(): Promise<void> {
    const sync = async () => {
      this.addSiteAddresses();
      if (!this.sitesStale || this.closed) {
        return;
      }
      await this.scan();
      this.sitesStale = false;
      this.reopening = true;
      this.abort?.abort();
      this.notify();
    };
    this.siteSync = this.siteSync.then(sync, sync);
    return this.siteSync;
  }

  /** `site` with its L1 account and, for a sidechain, the next `addressGap` addresses of its slot. */
  private withSiteKeys(site: SiteRecord, chain: ConnectChain, seed: Uint8Array): SiteRecord {
    const origin = paymentAccount(site.accountNumber);
    const keyed = { ...site, l1Account: connectSiteAccount(this.wallet.viewBytes, seed, origin) };
    if (chain === 'l1') {
      return keyed;
    }
    if (site.sidechainSlot === undefined) {
      throw new Error(`the ${chain} addresses of a site have no slot`);
    }
    const held = site.sidechainAddresses;
    const next = connectSidechainAddresses(seed, origin, held.length, addressGap, site.sidechainSlot, chain);
    return { ...keyed, sidechainAddresses: [...held, ...next] };
  }

  /** `site` with its count on `chain` raised to the last address with a payment, over a full gap. */
  private async scanSite(site: SiteRecord, chain: ConnectChain, seed: Uint8Array): Promise<SiteRecord> {
    let found = site;
    for (;;) {
      while (found.l1Account === '' || (chain !== 'l1' && found.sidechainAddresses.length < found.sidechainCount + addressGap)) {
        found = this.withSiteKeys(found, chain, seed);
      }
      const last = await this.lastUsed(chain, this.deriveSite(found, chain, countOf(found, chain), addressGap));
      if (last === undefined) {
        return found;
      }
      found = withCount(found, chain, last.index + 1);
    }
  }

  /** The state of `addresses`, as the server knows it at this time. */
  private async stateOf(chain: ConnectChain, addresses: WalletAddress[]): Promise<ChainState> {
    const { state } = await this.chain.getWalletState({
      addresses: addresses.map((a) => create(AddressSchema, { chain: toChain(chain), value: a.value })),
    });
    const known = state?.chains.find((c) => c.chain === toChain(chain));
    if (known === undefined) {
      throw new Error(`the server sent no ${chain} state`);
    }
    return known;
  }

  /** The last of `addresses` with a payment, in a block or not. */
  private async lastUsed(chain: ConnectChain, addresses: WalletAddress[]): Promise<WalletAddress | undefined> {
    const used = new Set((await this.stateOf(chain, addresses)).usedAddresses.map((a) => toHex(a.value)));
    return addresses.filter((a) => used.has(toHex(a.value))).at(-1);
  }

  /** True when one of `addresses` has a payment in a block, spent or not. */
  private async hasConfirmed(chain: ConnectChain, addresses: WalletAddress[]): Promise<boolean> {
    const { utxos, usedAddresses } = await this.stateOf(chain, addresses);
    if (utxos.some((u) => u.height !== undefined)) {
      return true;
    }
    let pageToken = '';
    while (usedAddresses.length > 0) {
      const res = await this.chain.listTransactions({ addresses: usedAddresses, pageToken, limit: 500 });
      if (res.transactions.some((tx) => tx.height !== undefined)) {
        return true;
      }
      pageToken = res.nextPageToken;
      if (pageToken === '') {
        break;
      }
    }
    return false;
  }

  /** The payment accounts that no record of another origin has. */
  private freeAccounts(origin: string): number[] {
    const held = new Set(this.siteRecords().flatMap((s) => (s.origin === origin ? [] : [s.accountNumber])));
    return Array.from({ length: accountLimit }, (_, i) => i).filter((i) => !held.has(i));
  }

  /**
   * Gives `origin` the first payment account that no site has and that has no payment. Accounts
   * with a payment become records of no site, so that the wallet watches their coins. Gives false when no account is free.
   */
  private async openAccount(
    origin: string,
    sites: SiteWriter,
    seed: Uint8Array,
    slots: ReadonlyMap<PaymentSidechain, number>,
  ): Promise<boolean> {
    for (;;) {
      const accountNumber = this.freeAccounts(origin).at(0);
      if (accountNumber === undefined) {
        return false;
      }
      const empty = newSite(paymentAccount(accountNumber), accountNumber);
      const found = await Promise.all(
        sequencesOf(empty, slots).map(async ({ chain, site }) => ({ chain, site: await this.scanSite(site, chain, seed) })),
      );
      const paid = found.filter(({ chain, site }) => countOf(site, chain) > 0);
      if (paid.length > 0) {
        for (const { chain, site } of paid) {
          await sites.add(site.origin, siteUpdate(empty, site, chain));
        }
        continue;
      }
      const [l1, ...sidechains] = found.map(({ chain, site }) => siteUpdate(empty, site, chain));
      if (await sites.claimAccount(origin, l1)) {
        for (const update of sidechains) {
          await sites.add(origin, update);
        }
        return true;
      }
    }
  }

  /** The slot for a new address on `chain`, from the enforcer. Undefined for L1. */
  private async addressSlot(chain: ConnectChain): Promise<number | undefined> {
    if (chain === 'l1') {
      return undefined;
    }
    const slot = (await activePaymentSlots(this.options.transport)).get(chain);
    if (slot === undefined) {
      throw new SiteError(errorCode.chainUnsupported, `${chain} is not active`);
    }
    return slot;
  }

  private async newAddress(origin: string, chain: ConnectChain, sites: SiteWriter): Promise<string> {
    let slot = await this.addressSlot(chain);
    if (this.accountRecord(origin, 'l1') === undefined) {
      const opened =
        this.freeAccounts(origin).length > 0 &&
        (await this.withSeed(async (seed) => this.openAccount(origin, sites, seed, await activePaymentSlots(this.options.transport))));
      if (!opened) {
        throw new SiteError(errorCode.limitExceeded, 'the wallet has no free payment account');
      }
    }
    for (let lost = 0; ; lost++) {
      const account = this.accountRecord(origin, chain, slot);
      if (account === undefined) {
        throw new Error('the vault lost the payment account of the site');
      }
      const { site, next } = await this.nextPosition(account, chain, Math.floor(lost / maxLostClaims));
      const [address] = this.deriveSite(site, chain, next, 1);
      const held = await sites.claimAddress(origin, siteUpdate(account, withCount(site, chain, next + 1), chain));
      if (held) {
        await this.syncSites();
      }
      const active = await this.addressSlot(chain);
      if (held && active === slot) {
        return address.text;
      }
      slot = active;
    }
  }

  /**
   * The position `skip` after the last given or paid address of `account`, and the account with the keys for it. Throws
   * when the `addressGap` addresses before it have no payment in a block: a restore from the seed stops at such a gap.
   */
  private async nextPosition(account: SiteRecord, chain: ConnectChain, skip: number): Promise<{ site: SiteRecord; next: number }> {
    let site = account;
    let next = countOf(site, chain) + skip;
    for (;;) {
      const ahead = this.deriveSite(site, chain, next, addressGap);
      const last = ahead.length > 0 ? await this.lastUsed(chain, ahead) : undefined;
      if (last !== undefined) {
        next = last.index + 1;
        continue;
      }
      if (next >= addressGap && !(await this.hasConfirmed(chain, this.deriveSite(site, chain, next - addressGap, addressGap)))) {
        throw new SiteError(errorCode.limitExceeded, `the last ${addressGap} addresses of this site have no confirmed payment`);
      }
      if (chain === 'l1' || next < site.sidechainAddresses.length) {
        return { site, next };
      }
      const short = site;
      site = await this.withSeed(async (seed) => this.withSiteKeys(short, chain, seed));
    }
  }

  private firstUnused(branch: Branch): WalletAddress {
    const isFree = this.unusedOn(chainOf(branch));
    const found = this.addresses[branch]
      .slice(0, this.counts[branch])
      .find((a) => !(branch === 'truthcoin' && a.index === truthcoinVoterIndex) && isFree(a));
    if (found === undefined) {
      throw new Error(`the wallet has no unused ${branch} address`);
    }
    return found;
  }

  private spendable(chain: Chain): Utxo[] {
    const spent = this.locallySpent(chain);
    return (this.chains.get(chain)?.utxos ?? []).filter(
      (u) => u.spentTxid.length === 0 && !spent.has(outputKey(chain, u.txid, u.vout)),
    );
  }

  /** The change output at `vout` of a sidechain send of `neededSats` from `coins`, or undefined for none. */
  private sideChange(coins: { valueSats: bigint }[], neededSats: bigint, address: Uint8Array, vout: number): LocalChange | undefined {
    const valueSats = sum(coins.map((c) => c.valueSats)) - neededSats;
    return valueSats > 0n ? { vout, valueSats, address } : undefined;
  }

  private ownAddress(utxo: Utxo): WalletAddress {
    const a = utxo.address && this.byKey.get(addressKey(utxo.address.chain, utxo.address.value));
    if (!a) {
      throw new Error('an output of the server is not at a wallet address');
    }
    return a;
  }

  private l1Coins(): L1Utxo[] {
    return this.spendable(Chain.L1).map((u) => {
      const a = this.ownAddress(u);
      return { txid: u.txid, vout: u.vout, valueSats: u.valueSats, change: a.branch === 'change', index: a.index, site: a.site };
    });
  }

  /** The largest Thunder coins until they pay `neededSats`. */
  private async thunderCoins(neededSats: bigint): Promise<{ coins: ThunderUtxo[]; keys: string[] }> {
    const mature = await this.thunderMature();
    const utxos = this.spendable(Chain.THUNDER).filter(mature).sort((a, b) =>
      a.valueSats < b.valueSats ? 1 : a.valueSats > b.valueSats ? -1 : 0,
    );
    const coins: ThunderUtxo[] = [];
    const keys: string[] = [];
    let total = 0n;
    for (const u of utxos) {
      if (total >= neededSats) {
        break;
      }
      const a = this.ownAddress(u);
      coins.push({
        outpoint: thunderOutPoint(u),
        address: a.value,
        valueSats: u.valueSats,
        addressIndex: a.index,
        siteOrigin: a.site?.origin,
        siteSlot: a.site?.slot,
        withdrawal: u.withdrawal && {
          mainchainAddress: u.withdrawal.mainchainAddress,
          mainchainFeeSats: u.withdrawal.mainchainFeeSats,
        },
      });
      keys.push(outputKey(Chain.THUNDER, u.txid, u.vout));
      total += u.valueSats;
    }
    if (total < neededSats) {
      throw new InsufficientFunds(neededSats, total);
    }
    return { coins, keys };
  }

  /** Whether Thunder lets the next block spend a Thunder output. */
  private async thunderMature(): Promise<(u: Utxo) => boolean> {
    const heights = { l1Tip: this.tipHeight('l1'), thunderTip: this.tipHeight('thunder') };
    return (u) => thunderOutputMature(u, heights);
  }

  /** Whether BitNames lets the next block spend a BitNames output. */
  private async bitnamesMature(): Promise<(u: Utxo) => boolean> {
    const heights = { l1Tip: this.tipHeight('l1'), bitnamesTip: this.chains.get(Chain.BITNAMES)?.tip?.height ?? 0 };
    return (u) => bitnamesOutputMature(u, heights);
  }

  depositOutputs(chain: DepositChain): DepositOutput[] {
    const c = chain === 'thunder' ? Chain.THUNDER : Chain.BITNAMES;
    return this.spendable(c).flatMap((u) => {
      const txid = c === Chain.THUNDER ? depositTxid(u) : bitnamesDepositTxid(u);
      return txid === undefined ? [] : [{ txid, valueSats: u.valueSats, spendableL1Height: u.spendableL1Height }];
    });
  }

  /** Reads the L1 heights of new deposits from the drivechain activity. */
  private async loadDepositHeights(deposits: (string | undefined)[]): Promise<void> {
    if (deposits.some((txid) => txid !== undefined && !this.depositHeights.has(txid))) {
      const activity = await this.drivechain.listDrivechainActivity({});
      for (const e of activity.events) {
        if (e.kind === DrivechainEventKind.DEPOSIT) {
          this.depositHeights.set(e.txid, e.blockHeight);
        }
      }
      for (const txid of deposits) {
        if (txid !== undefined && !this.depositHeights.has(txid)) {
          this.depositHeights.set(txid, null);
        }
      }
    }
  }

  /** The mature Truthcoin coins, largest first and held reveal coins last. The signer spends them in order until they pay. */
  private async truthcoinCoins(): Promise<{ coins: TruthcoinUtxo[]; keys: string[] }> {
    const mature = await this.truthcoinMature();
    const holds = new Set((this.options.revealHolds?.() ?? []).map((h) => `${toHex(h.sealTxid)}:${h.voterKeyIndex}`));
    const held = (u: Utxo) => {
      const a = this.ownAddress(u);
      return a.site === undefined && holds.has(`${toHex(u.txid)}:${a.index}`);
    };
    const spent = this.locallySpent(Chain.TRUTHCOIN);
    const unspent = this.withLocalChange(Chain.TRUTHCOIN).filter(
      (u) => u.spentTxid.length === 0 && !spent.has(outputKey(Chain.TRUTHCOIN, u.txid, u.vout)),
    );
    const utxos = unspent.filter(mature).sort((a, b) =>
      held(a) !== held(b) ? (held(a) ? 1 : -1) : a.valueSats < b.valueSats ? 1 : a.valueSats > b.valueSats ? -1 : 0,
    );
    return {
      coins: utxos.map((u) => {
        const a = this.ownAddress(u);
        return {
          outpoint: truthcoinOutPoint(u),
          address: a.value,
          valueSats: u.valueSats,
          keyIndex: a.index,
          siteOrigin: a.site?.origin,
          siteSlot: a.site?.slot,
          held: held(u),
          withdrawal: u.withdrawal && {
            mainchainAddress: u.withdrawal.mainchainAddress,
            mainchainFeeSats: u.withdrawal.mainchainFeeSats,
          },
        };
      }),
      keys: utxos.map((u) => outputKey(Chain.TRUTHCOIN, u.txid, u.vout)),
    };
  }

  /** Asks the passkey, signs with the coins, then broadcasts. The change goes to the first unused address. */
  private async signTruthcoin(
    sign: (seed: Uint8Array, coins: TruthcoinUtxo[], change: Uint8Array) => Uint8Array,
    picked?: { coins: TruthcoinUtxo[]; keys: string[] },
  ): Promise<string> {
    await this.ensureTruthcoin();
    const { coins, keys } = picked ?? (await this.truthcoinCoins());
    const change = this.firstUnused('truthcoin').value;
    const raw = await this.options.seeds.withSeed(this.wallet.id, (seed) => sign(seed, coins, change));
    return this.broadcastTruthcoin(raw, keys);
  }

  /** Broadcasts a signed Truthcoin transaction. The signer spent a prefix of the coins of `keys`. */
  private broadcastTruthcoin(raw: Uint8Array, keys: string[]): Promise<string> {
    const owned = txValueOutputs(raw).flatMap((o) => {
      const a = this.addresses.truthcoin.find((t) => t.text === o.address);
      return a ? [{ vout: o.vout, valueSats: o.valueSats, address: a.value }] : [];
    });
    return this.broadcast(Chain.TRUTHCOIN, raw, keys.slice(0, txInputCount(raw)), owned, 0n);
  }

  /** Whether Truthcoin lets the next block spend a Truthcoin output. */
  private async truthcoinMature(): Promise<(u: Utxo) => boolean> {
    await this.loadDepositHeights((this.chains.get(Chain.TRUTHCOIN)?.utxos ?? []).map(truthcoinDepositTxid));
    const heights = {
      network: this.network,
      l1Tip: this.tipHeight('l1'),
      truthcoinTip: this.chains.get(Chain.TRUTHCOIN)?.tip?.height ?? 0,
      depositHeights: this.depositHeights,
    };
    return (u) => truthcoinOutputMature(u, heights);
  }

  private async serverSwap(swapId: string) {
    const swap = (await this.swaps.listSwaps({})).swaps.find((s) => toHex(s.id) === swapId);
    if (swap === undefined) {
      throw new Error('the server does not know the swap');
    }
    return swap;
  }

  private withSeed<T>(use: (seed: Uint8Array) => T | Promise<T>): Promise<T> {
    return this.options.seeds.withSeed(this.wallet.id, use);
  }

  /** Adds the Coinshift addresses to the wallet at its first Coinshift receive, then watches them. */
  private async ensureCoinshift(): Promise<void> {
    if (this.wallet.view.coinshiftAddresses.length > 0) {
      return;
    }
    this.wallet = await this.options.seeds.addCoinshiftAddresses(this.wallet.id);
    await this.scan();
    this.reopening = true;
    this.abort?.abort();
  }

  /** Adds the BitNames addresses to the wallet at its first BitNames receive, then watches them. */
  private async ensureBitnames(): Promise<void> {
    if (this.wallet.view.bitnamesAddresses.length > 0) {
      return;
    }
    this.wallet = await this.options.seeds.addBitnamesAddresses(this.wallet.id);
    await this.scan();
    this.reopening = true;
    this.abort?.abort();
  }

  /** True for a BitNames output that is no value coin: a name, a reservation, a withdrawal, or the change of an open claim. */
  private bitnamesHeld(u: Utxo): boolean {
    if (u.bitname !== undefined || u.withdrawal !== undefined) {
      return true;
    }
    const txid = toHex(u.txid);
    return !this.released.has(txid) && this.claimStore.list().some((c) => c.reservationTxid === txid);
  }

  /** The largest mature BitNames value coins in a block until they pay `neededSats`. The node refuses to spend a mempool output. */
  private async bitnamesCoins(neededSats: bigint, from: (a: WalletAddress) => boolean = () => true): Promise<{ coins: BitNamesUtxo[]; keys: string[] }> {
    const mature = await this.bitnamesMature();
    const utxos = this.spendable(Chain.BITNAMES)
      .filter((u) => u.height !== undefined && !this.bitnamesHeld(u) && mature(u) && from(this.ownAddress(u)))
      .sort((a, b) => (a.valueSats < b.valueSats ? 1 : a.valueSats > b.valueSats ? -1 : 0));
    const coins: BitNamesUtxo[] = [];
    const keys: string[] = [];
    let total = 0n;
    for (const u of utxos) {
      if (total >= neededSats) {
        break;
      }
      const a = this.ownAddress(u);
      coins.push({
        outpoint: bitnamesOutPoint(u),
        address: a.value,
        valueSats: u.valueSats,
        keyIndex: a.index,
        siteOrigin: a.site?.origin,
        siteSlot: a.site?.slot,
      });
      keys.push(outputKey(Chain.BITNAMES, u.txid, u.vout));
      total += u.valueSats;
    }
    if (total < neededSats) {
      throw new InsufficientFunds(neededSats, total);
    }
    return { coins, keys };
  }

  /** The largest Coinshift coins that no swap locks, until they pay `neededSats`. */
  private coinshiftCoins(neededSats: bigint): { coins: CoinshiftUtxo[]; keys: string[] } {
    const utxos = this.spendable(Chain.COINSHIFT)
      .filter((u) => u.swapId.length === 0)
      .sort((a, b) => (a.valueSats < b.valueSats ? 1 : a.valueSats > b.valueSats ? -1 : 0));
    const coins: CoinshiftUtxo[] = [];
    const keys: string[] = [];
    let total = 0n;
    for (const u of utxos) {
      if (total >= neededSats) {
        break;
      }
      const a = this.ownAddress(u);
      coins.push({
        outpoint: coinshiftOutPoint(u),
        address: a.value,
        valueSats: u.valueSats,
        addressIndex: a.index,
        withdrawal: u.withdrawal && {
          mainchainAddress: u.withdrawal.mainchainAddress,
          mainchainFeeSats: u.withdrawal.mainchainFeeSats,
        },
      });
      keys.push(outputKey(Chain.COINSHIFT, u.txid, u.vout));
      total += u.valueSats;
    }
    if (total < neededSats) {
      throw new InsufficientFunds(neededSats, total);
    }
    return { coins, keys };
  }

  /** Broadcasts a Coinshift spend of `coins`, with its change at `changeVout`. */
  private broadcastCoinshift(
    raw: Uint8Array,
    coins: CoinshiftUtxo[],
    keys: string[],
    neededSats: bigint,
    changeAddress: Uint8Array,
    feeSats: bigint,
    changeVout = 1,
  ): Promise<string> {
    const change = this.sideChange(coins, neededSats, changeAddress, changeVout);
    return this.broadcast(Chain.COINSHIFT, raw, keys, change ? [change] : [], feeSats);
  }

  private rate(feeRateSatVb?: number): Promise<number> {
    return feeRateSatVb === undefined ? this.feeRate() : Promise.resolve(feeRateSatVb);
  }

  private async buildSend(to: string, amountSats: bigint, feeRateSatVb?: number): Promise<L1Built> {
    return this.buildRequest({ recipients: [{ address: to, valueSats: amountSats }], feeRateSatVb: await this.rate(feeRateSatVb) }, []);
  }

  /** The deposits of `request`, each with the CTIP of its slot. */
  private depositsOf(request: L1SendRequest): Promise<L1Deposit[]> {
    return Promise.all(
      (request.deposits ?? []).map(async (d) => ({
        slot: d.slot,
        ctip: await this.ctip(d.slot),
        destination: d.destination.trim(),
        amountSats: d.amountSats,
      })),
    );
  }

  /** Builds from the coins of `request.inputs`, or picks from all coins when it has none. */
  private buildRequest(request: L1SendRequest, deposits: L1Deposit[]): L1Built {
    let coins = this.l1Coins();
    if (request.inputs && request.inputs.length > 0) {
      const wanted = new Set(request.inputs.map((i) => `${i.txid}:${i.vout}`));
      coins = coins.filter((c) => wanted.delete(`${txidHex(Chain.L1, c.txid)}:${c.vout}`));
      if (wanted.size > 0) {
        throw new Error('a selected coin is not a spendable coin of the wallet');
      }
    }
    const select = (recipients: L1SendRequest['recipients']): L1Built => {
      const build = (from: L1Utxo[]) =>
        buildL1Send(
          this.wallet.viewBytes,
          from,
          deposits,
          recipients.map((r) => ({ address: r.address.trim(), valueSats: r.valueSats })),
          request.feeRateSatVb,
          this.firstUnused('change').index,
          request.opReturn,
        );
      if (request.order === undefined) {
        return build(coins);
      }
      const ordered = orderCoins(coins, request.order);
      for (let n = 1; n < ordered.length; n++) {
        try {
          return build(ordered.slice(0, n));
        } catch (err) {
          if (!(err instanceof InsufficientFunds)) {
            throw err;
          }
        }
      }
      return build(ordered);
    };
    const payer = request.feeFrom?.trim();
    if (payer === undefined) {
      return select(request.recipients);
    }
    const paying = request.recipients.find((r) => r.address.trim() === payer);
    if (paying === undefined) {
      throw new Error('the fee payer is not a recipient of the send');
    }
    // The fee depends on the coins, and the coins on the amount: try until the fee holds.
    let fee = 0n;
    let fit: L1Built | undefined;
    for (let i = 0; i < 16; i++) {
      if (paying.valueSats <= fee) {
        throw new InsufficientFunds(fee, paying.valueSats);
      }
      let built: L1Built;
      try {
        built = select(request.recipients.map((r) => (r === paying ? { ...r, valueSats: r.valueSats - fee } : r)));
      } catch (err) {
        if (!(err instanceof InsufficientFunds)) {
          throw err;
        }
        const short = err.neededSats - err.availableSats;
        fee += short > 0n ? short : BigInt(Math.ceil(request.feeRateSatVb * inputVBytes));
        continue;
      }
      if (built.preview.feeSats === fee) {
        return built;
      }
      if (built.preview.feeSats < fee) {
        fit = built;
      }
      fee = built.preview.feeSats;
    }
    if (fit === undefined) {
      throw new Error('could not find a fee that the recipient pays');
    }
    return fit;
  }

  /** The CTIP of sidechain `slot`. Its opcode is the one that the enforcer reads. */
  private async ctip(slot: number): Promise<DepositCtip> {
    const sidechain = (await this.drivechain.listSidechains({})).sidechains.find((s) => s.slot === slot);
    if (sidechain === undefined) {
      throw new Error(`slot ${slot} has no active sidechain`);
    }
    if (sidechain.chaintipTxid === '') {
      throw new Error(`sidechain ${slot} has no treasury output yet, so the browser wallet cannot make its first deposit`);
    }
    const txid = fromHex(sidechain.chaintipTxid).reverse();
    const [tx] = (await this.chain.getTransactions({ chain: Chain.L1, txids: [txid] })).transactions;
    if (tx === undefined) {
      throw new Error(`the server has no treasury transaction ${sidechain.chaintipTxid} of sidechain ${slot}`);
    }
    return { txid, vout: sidechain.chaintipVout, raw: tx.raw };
  }

  private async buildDeposit(slot: number, destination: string, amountSats: bigint, feeRateSatVb?: number): Promise<L1Built> {
    const request: L1SendRequest = {
      recipients: [],
      deposits: [{ slot, destination, amountSats }],
      feeRateSatVb: await this.rate(feeRateSatVb),
    };
    return this.buildRequest(request, await this.depositsOf(request));
  }

  /** Gets the raw previous transactions, asks the passkey, signs, drops the seed, then broadcasts. */
  private async signAndBroadcast(built: L1Built): Promise<string> {
    const prev = await this.prevTxs(built);
    const raw = await this.options.seeds.withSeed(this.wallet.id, (seed) => signL1(built.psbt, seed, prev));
    return this.broadcastL1(built, raw);
  }

  /** The raw previous transaction of each input of built. */
  private async prevTxs(built: L1Built): Promise<Uint8Array[]> {
    const txids = [...new Map(built.preview.inputs.map((i) => [toHex(i.txid), i.txid])).values()];
    return (await this.chain.getTransactions({ chain: Chain.L1, txids })).transactions.map((t) => t.raw);
  }

  private broadcastL1(built: L1Built, raw: Uint8Array): Promise<string> {
    const owned = built.preview.outputs.flatMap((o, vout) =>
      this.byKey.has(addressKey(Chain.L1, o.scriptPubkey)) ? [{ vout, valueSats: o.valueSats, address: o.scriptPubkey }] : [],
    );
    return this.broadcast(
      Chain.L1,
      raw,
      built.preview.inputs.map((i) => outputKey(Chain.L1, i.txid, i.vout)),
      owned,
      built.preview.feeSats,
    );
  }

  /** Broadcasts raw, then holds it as a local send until the server state shows it. */
  private async broadcast(
    chain: Chain,
    raw: Uint8Array,
    inputs: string[],
    owned: LocalChange[],
    feeSats: bigint,
  ): Promise<string> {
    const txid = (await this.chain.broadcast({ chain, raw })).txid;
    const state = this.chains.get(chain);
    const keys = new Set(inputs);
    const inSats = sum((state?.utxos ?? []).filter((u) => keys.has(outputKey(chain, u.txid, u.vout))).map((u) => u.valueSats));
    const hex = txidHex(chain, txid);
    if (chain === Chain.L1) {
      this.rawTxs.set(hex, raw);
    }
    const send: LocalSend = {
      chain,
      txid,
      inputs: keys,
      owned: owned.map((o) =>
        create(UtxoSchema, {
          address: { chain, value: o.address },
          txid,
          vout: o.vout,
          valueSats: o.valueSats,
          thunderOutpoint: chain === Chain.THUNDER ? { kind: { case: 'regular', value: { txid, vout: o.vout } } } : undefined,
          truthcoinOutpoint: chain === Chain.TRUTHCOIN ? { kind: { case: 'regular', value: { txid, vout: o.vout } } } : undefined,
          coinshiftOutpoint: chain === Chain.COINSHIFT ? { kind: { case: 'regular', value: { txid, vout: o.vout } } } : undefined,
          bitnamesOutpoint: chain === Chain.BITNAMES ? { kind: { case: 'regular', value: { txid, vout: o.vout } } } : undefined,
        }),
      ),
      tx: {
        txid: hex,
        amountSats: sum(owned.map((o) => o.valueSats)) - inSats,
        feeSats,
        time: Math.floor(Date.now() / 1000),
        confirmed: false,
      },
    };
    if (!serverKnows(send, state, localOutputs(this.pending))) {
      this.pending.push(send);
    }
    this.notify();
    return hex;
  }
}
