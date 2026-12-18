import type { Client } from '@connectrpc/connect';
import { type CreateMultisigWalletResponse, NodeMode, type WalletManagerService, WalletType } from '@/gen/walletmanager/v1/walletmanager_pb';
import { descriptorTokens, checksumError, numsInternalKey } from '@/lib/descriptor';
import { keyExpressionPattern, parseWalletExportJson, pickKeyForScriptType, type UrKey, xpubPattern } from '@/lib/ur-key';
import { nextWalletName } from '@/lib/wallet-setup';

type Wallet = Client<typeof WalletManagerService>;
type CallOptions = { headers?: Record<string, string> };

export const maxCosigners = 15;

export type CosignerSource = 'software' | 'xpub' | 'file' | 'qr';

/** One cosigner key. A key with a mnemonic is held on disk and can sign; the rest sign elsewhere. */
export type Keystore = {
  owner: string;
  xpub: string;
  /** Full account path, such as m/48'/1'/0'/2'. Empty for a bare pasted xpub. */
  derivationPath: string;
  fingerprint?: string;
  /** Account path without the leading m/. */
  originPath?: string;
  mnemonic?: string;
  passphrase?: string;
  /** Account private key of an imported descriptor. */
  xprv?: string;
  /** Single-sig watch descriptor the backend built for the key. */
  descriptor?: string;
  source?: CosignerSource;
  /** A held key whose path or script changed. It derives again before the wallet is made. */
  stale?: boolean;
};

export type Provider = 'electrum' | 'core';

export const isFilled = (k: Keystore) => k.xpub !== '';
export const isHeld = (k: Keystore) => (k.mnemonic ?? '') !== '';

export const emptyKeystore = (i: number): Keystore => ({ owner: `Key ${i + 1}`, xpub: '', derivationPath: '' });

export const addressTypes: Record<string, string> = {
  wpkh: 'Native Segwit (bc1q...)',
  wsh: 'Native Segwit (bc1q...)',
  tr: 'Taproot (bc1p...)',
  'sh-wpkh': 'Nested Segwit (3...)',
  'sh-wsh': 'Nested Segwit (3...)',
  pkh: 'Legacy (1...)',
  sh: 'Legacy (3...)',
};

export const singleScripts = ['wpkh', 'tr', 'sh-wpkh', 'pkh'];
export const multiScripts = ['wsh', 'tr', 'sh-wsh', 'sh'];

/** The backend's single-sig script name for a descriptor script type. */
export function hotScriptType(scriptType: string): string {
  switch (scriptType) {
    case 'pkh':
      return 'legacy';
    case 'sh-wpkh':
      return 'nested-segwit';
    case 'tr':
      return 'taproot';
    default:
      return 'native-segwit';
  }
}

export function isPlausibleXpub(input: string): boolean {
  return xpubPattern.test(input.trim());
}

/** Reads "[fingerprint/origin]xpub" or a bare xpub. */
export function parseKeyExpression(raw: string): { xpub: string; fingerprint?: string; originPath?: string } {
  const trimmed = raw.trim();
  const m = keyExpressionPattern.exec(trimmed);
  if (m) {
    return { xpub: m[3].trim(), fingerprint: m[1], originPath: m[2] || undefined };
  }
  return { xpub: trimmed };
}

/** A watch-only key from a pasted key expression, or null when it is not a plausible xpub. */
export function keystoreFromRaw(raw: string, owner: string, source: CosignerSource): Keystore | null {
  const k = parseKeyExpression(raw);
  if (!isPlausibleXpub(k.xpub)) {
    return null;
  }
  return {
    owner,
    xpub: k.xpub,
    fingerprint: k.fingerprint,
    originPath: k.originPath,
    derivationPath: k.originPath ? `m/${k.originPath}` : '',
    source,
  };
}

/** Puts a new public key in place. The old private key belongs to the old public key, so it goes. */
export function replaceKey(k: Keystore, raw: string): Keystore | null {
  const parsed = parseKeyExpression(raw);
  if (!isPlausibleXpub(parsed.xpub)) {
    return null;
  }
  return {
    ...k,
    xpub: parsed.xpub,
    xprv: undefined,
    fingerprint: parsed.fingerprint,
    originPath: parsed.originPath,
    derivationPath: parsed.originPath ? `m/${parsed.originPath}` : '',
  };
}

export function keystoreFromUrKey(key: UrKey, fallbackOwner: string, source: CosignerSource): Keystore {
  const origin = key.originPath || undefined;
  return {
    owner: key.name || fallbackOwner,
    xpub: key.xpub,
    fingerprint: key.fingerprint,
    originPath: origin,
    derivationPath: origin ? `m/${origin}` : '',
    source,
  };
}

/** The key of a wallet export file for scriptType, or null when the file holds no key. */
export function parseKeyFile(content: string, scriptType: string, fallbackOwner: string): Keystore | null {
  try {
    const key = pickKeyForScriptType(parseWalletExportJson(content), scriptType);
    return key && isPlausibleXpub(key.xpub) ? keystoreFromUrKey(key, fallbackOwner, 'file') : null;
  } catch {
    return null;
  }
}

type PolicyKey = { xpub: string; fingerprint: string; originPath: string; xprv?: string };

/** The keys a descriptor policy names. A key of previous with the same xpub stays, and takes the origin it lacks. */
export function keystoresFromPolicy(keys: PolicyKey[], previous: Keystore[] = []): Keystore[] {
  return keys.map((key, i) => {
    const kept = previous.find((k) => k.xpub === key.xpub);
    if (kept) {
      return kept.originPath || !key.originPath
        ? kept
        : {
            ...kept,
            fingerprint: key.fingerprint || undefined,
            originPath: key.originPath,
            derivationPath: `m/${key.originPath}`,
          };
    }
    return {
      owner: `Key ${i + 1}`,
      xpub: key.xpub,
      fingerprint: key.fingerprint || undefined,
      originPath: key.originPath || undefined,
      derivationPath: key.originPath ? `m/${key.originPath}` : '',
      xprv: key.xprv || undefined,
      source: 'xpub',
    };
  });
}

/** The quorum state of the setup page. */
export type Quorum = { m: number; n: number; scriptType: string; keystores: Keystore[]; selected: number };

const clamp = (v: number, lo: number, hi: number) => Math.min(Math.max(v, lo), hi);

/** Drops the paths that the standard path of a new policy replaces. A key with its own origin keeps it. */
function resetPendingPaths(keystores: Keystore[]): Keystore[] {
  return keystores.map((k) => {
    if (isHeld(k)) {
      return { ...k, derivationPath: '', stale: true };
    }
    return k.originPath === undefined ? { ...k, derivationPath: '' } : k;
  });
}

function resize(keystores: Keystore[], n: number): Keystore[] {
  return Array.from({ length: n }, (_, i) => keystores[i] ?? emptyKeystore(i));
}

/** Sets m and n. One key is single-sig, so a step across one key swaps the script family. */
export function changeQuorum(q: Quorum, m: number, n: number): Quorum {
  const total = clamp(n, 1, maxCosigners);
  const wasSingle = q.n === 1;
  const single = total === 1;
  let keystores = q.keystores;
  let scriptType = q.scriptType;
  if (wasSingle !== single) {
    scriptType = single ? 'wpkh' : 'wsh';
    keystores = resetPendingPaths(keystores);
  }
  keystores = resize(keystores, total);
  return { m: clamp(m, 1, total), n: total, scriptType, keystores, selected: Math.min(q.selected, total - 1) };
}

/** Adds an empty key and selects it. A second key makes the wallet 2-of-2 multisig. */
export function addKey(q: Quorum): Quorum {
  if (q.n >= maxCosigners) {
    return q;
  }
  const n = q.n + 1;
  const two = n === 2;
  const keystores = resize(two ? resetPendingPaths(q.keystores) : q.keystores, n);
  return { m: two ? 2 : q.m, n, scriptType: two ? 'wsh' : q.scriptType, keystores, selected: n - 1 };
}

/** Removes a key. Default names follow the new order. */
export function removeKey(q: Quorum, index: number): Quorum {
  if (q.n <= 1) {
    return q;
  }
  let keystores = q.keystores.filter((_, i) => i !== index);
  const n = keystores.length;
  let scriptType = q.scriptType;
  if (n === 1) {
    scriptType = 'wpkh';
    keystores = resetPendingPaths(keystores);
  }
  keystores = keystores.map((k, i) => (/^Key \d+$/.test(k.owner) ? { ...k, owner: `Key ${i + 1}` } : k));
  return { m: Math.min(q.m, n), n, scriptType, keystores, selected: Math.min(q.selected, n - 1) };
}

/** Sets the script type. Held keys derive again at the standard path of the new type. */
export function changeScript(q: Quorum, scriptType: string): Quorum {
  return { ...q, scriptType, keystores: resetPendingPaths(q.keystores) };
}

export function quorumLabel(m: number, n: number): string {
  const sigs = m === 1 ? '1 signature' : `${m} signatures`;
  const keys = n === 1 ? '1 key' : `${n} keys`;
  return `Require ${sigs} to move funds, out of ${keys} total`;
}

/** Why the keys cannot make a wallet, or null when they can. */
export function keysError(keystores: Keystore[]): string | null {
  if (!keystores.every(isFilled)) {
    return 'Add a key to every cosigner slot';
  }
  if (new Set(keystores.map((k) => k.xpub)).size !== keystores.length) {
    return 'Each cosigner must use a different key';
  }
  return null;
}

/** The descriptor the keys and the policy make. An empty slot shows its name. */
export function descriptorPreview(q: Quorum): string {
  const parts = q.keystores.slice(0, q.n).map((k) => {
    if (!isFilled(k)) {
      return k.owner.replaceAll(' ', '');
    }
    return k.fingerprint && k.originPath ? `[${k.fingerprint}/${k.originPath}]${k.xpub}` : k.xpub;
  });
  if (q.n === 1) {
    const key = parts[0];
    switch (q.scriptType) {
      case 'pkh':
        return `pkh(${key})`;
      case 'sh-wpkh':
        return `sh(wpkh(${key}))`;
      case 'tr':
        return `tr(${key})`;
      default:
        return `wpkh(${key})`;
    }
  }
  if (q.scriptType === 'tr') {
    return `tr(${numsInternalKey},sortedmulti_a(${q.m},${parts.join(',')}))`;
  }
  const inner = `sortedmulti(${q.m},${parts.join(',')})`;
  switch (q.scriptType) {
    case 'sh':
      return `sh(${inner})`;
    case 'sh-wsh':
      return `sh(wsh(${inner}))`;
    default:
      return `wsh(${inner})`;
  }
}

/** Bitcoin Core cannot watch a taproot multisig. */
export function coreAvailable(single: boolean, scriptType: string): boolean {
  return single || scriptType !== 'tr';
}

/** The provider a wallet is made with: the pick, unless that pick is not on offer. */
export function effectiveProvider(pick: Provider, single: boolean, scriptType: string, runsLocal: boolean): Provider {
  if (!coreAvailable(single, scriptType) || !runsLocal) {
    return 'electrum';
  }
  return pick;
}

/** A light node runs no Bitcoin Core, so only Electrum serves it. */
export const runsLocalBackends = (mode: NodeMode | undefined) => mode !== NodeMode.LIGHT;

export const defaultProvider = (mode: NodeMode | undefined): Provider => (runsLocalBackends(mode) ? 'core' : 'electrum');

export function multisigWalletType(provider: Provider, scriptType: string): WalletType {
  return provider === 'core' && scriptType !== 'tr' ? WalletType.BITCOIN_CORE : WalletType.ELECTRUM;
}

export function cosignerInputs(keystores: Keystore[]) {
  return keystores.map((k) => ({
    xpub: k.xpub,
    originPath: k.originPath ?? '',
    fingerprint: k.fingerprint ?? '',
    mnemonic: k.mnemonic ?? '',
    xprv: k.xprv ?? '',
    passphrase: k.passphrase ?? '',
  }));
}

/** The Coldcard multisig setup file, or null for taproot or a key with no fingerprint. */
export function coldcardConfig(m: number, n: number, scriptType: string, keystores: Keystore[], walletName: string): string | null {
  const format = { sh: 'P2SH', 'sh-wsh': 'P2SH-P2WSH', wsh: 'P2WSH' }[scriptType];
  if (!format || keystores.some((k) => !k.fingerprint)) {
    return null;
  }
  const name = walletName.replace(/[^A-Za-z0-9_]/g, '').slice(0, 20) || 'multisig';
  const lines = ['# Coldcard Multisig setup file', `Name: ${name}`, `Policy: ${m} of ${n}`, `Format: ${format}`, ''];
  for (const k of keystores) {
    if (k.originPath) {
      lines.push(`Derivation: m/${k.originPath}`);
    }
    lines.push(`${(k.fingerprint ?? '').toUpperCase()}: ${k.xpub}`);
  }
  return `${lines.join('\n')}\n`;
}

/** The Bitcoin Core command that watches a new multisig wallet, with a rescan from its first possible coin. */
export function coreImportCommand(created: Pick<CreateMultisigWalletResponse, 'receiveDescriptor' | 'changeDescriptor' | 'rescanFrom'>): string {
  const from = Number(created.rescanFrom);
  return (
    "importdescriptors '[" +
    `{"desc":"${created.receiveDescriptor}","active":true,"internal":false,"timestamp":${from},"range":[0,999]},` +
    `{"desc":"${created.changeDescriptor}","active":true,"internal":true,"timestamp":${from},"range":[0,999]}` +
    "]'"
  );
}

/** A multisig wallet the page made, with what the export dialog shows. */
export type CreatedMultisig = { name: string; created: CreateMultisigWalletResponse; coldcard: string | null };

type Make = { taken: string[]; provider: Provider; callOptions: CallOptions };

/** Makes an m-of-n multisig wallet over keystores. */
export async function createMultisig(
  wallet: Wallet,
  spec: { m: number; n: number; scriptType: string; keystores: Keystore[] },
  opts: Make,
): Promise<CreatedMultisig> {
  const name = nextWalletName(opts.taken);
  const created = await wallet.createMultisigWallet(
    {
      name,
      m: spec.m,
      n: spec.n,
      scriptType: spec.scriptType,
      cosigners: cosignerInputs(spec.keystores),
      walletType: multisigWalletType(opts.provider, spec.scriptType),
    },
    opts.callOptions,
  );
  return { name, created, coldcard: coldcardConfig(spec.m, spec.n, spec.scriptType, spec.keystores, name) };
}

/** A single-sig wallet: a seed makes a spending wallet, an xpub or descriptor a watch-only one. */
export type SingleSig = {
  scriptType: string;
  mnemonic?: string;
  passphrase?: string;
  derivationPath?: string;
  xpubOrDescriptor?: string;
};

/** Makes a single-sig wallet on the provider. */
export async function createSingle(wallet: Wallet, single: SingleSig, opts: Make): Promise<string> {
  const name = nextWalletName(opts.taken);
  const mnemonic = single.mnemonic ?? '';
  if (mnemonic === '' && opts.provider === 'core') {
    await wallet.createWatchOnlyWallet({ name, xpubOrDescriptor: single.xpubOrDescriptor ?? '' }, opts.callOptions);
  } else if (mnemonic === '') {
    await wallet.createElectrumWallet({ name, xpubOrDescriptor: single.xpubOrDescriptor ?? '', scriptType: single.scriptType }, opts.callOptions);
  } else if (opts.provider === 'core') {
    await wallet.generateWallet(
      {
        name,
        customMnemonic: mnemonic,
        passphrase: single.passphrase ?? '',
        scriptType: single.scriptType,
        derivationPath: single.derivationPath ?? '',
      },
      opts.callOptions,
    );
  } else {
    await wallet.createElectrumWallet(
      {
        name,
        customMnemonic: mnemonic,
        passphrase: single.passphrase ?? '',
        scriptType: single.scriptType,
        derivationPath: single.derivationPath ?? '',
      },
      opts.callOptions,
    );
  }
  return name;
}

/** Why a pasted descriptor cannot go to the backend, or null when it can. */
export function descriptorInputError(text: string): string | null {
  if (text.trim() === '') {
    return 'Paste a descriptor';
  }
  for (const token of descriptorTokens(text)) {
    const err = checksumError(token);
    if (err) {
      return err;
    }
  }
  return null;
}

/** The outcome of an import: the name of the new wallet, and the export of a multisig one. */
export type Imported = { name: string; multisig: CreatedMultisig | null };

/** Makes a watch-only, spending or multisig wallet from a descriptor. A wrong checksum stops it before any call. */
export async function importDescriptor(wallet: Wallet, text: string, opts: Make): Promise<Imported> {
  const err = descriptorInputError(text);
  if (err) {
    throw new Error(err);
  }
  const policy = await wallet.validateDescriptor({ descriptor: text }, opts.callOptions);
  if (policy.multisig) {
    const multisig = await createMultisig(
      wallet,
      { m: policy.m, n: policy.n, scriptType: policy.scriptType, keystores: keystoresFromPolicy(policy.keys) },
      opts,
    );
    return { name: multisig.name, multisig };
  }
  const name = nextWalletName(opts.taken);
  if (policy.keys.some((k) => k.xprv !== '')) {
    if (opts.provider === 'core') {
      await wallet.generateWallet({ name, privateDescriptor: policy.descriptor }, opts.callOptions);
    } else {
      await wallet.createElectrumWallet({ name, privateDescriptor: policy.descriptor }, opts.callOptions);
    }
    return { name, multisig: null };
  }
  const single = await createSingle(wallet, { scriptType: hotScriptType(policy.scriptType), xpubOrDescriptor: policy.descriptor }, opts);
  return { name: single, multisig: null };
}

/** Makes a multisig wallet from a multisig config file: Coldcard text, Sparrow, Specter or Caravan. */
export async function importMultisigConfig(wallet: Wallet, content: string, opts: Make): Promise<Imported> {
  const config = await wallet.parseMultisigConfig({ content });
  const multisig = await createMultisig(
    wallet,
    {
      m: config.m,
      n: config.n,
      scriptType: config.scriptType || 'wsh',
      keystores: keystoresFromPolicy(config.cosigners.map((c) => ({ ...c, xprv: '' }))),
    },
    opts,
  );
  return { name: multisig.name, multisig };
}
