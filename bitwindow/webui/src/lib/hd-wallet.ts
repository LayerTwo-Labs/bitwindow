import { Code, ConnectError } from '@connectrpc/connect';
import type { ExploreSeedResponse, ExploredKey } from '@/gen/walletmanager/v1/walletmanager_pb';
import { shortId } from '@/lib/format';
import { coinType } from '@/lib/multisig';

export const entriesPerPage = 20;
export const hiddenKey = '••••••••••••••••';
export const keyPreviewLength = 12;

/** The BIP84 receive chain of the wallet on the network. */
export function defaultDerivationPath(network: string): string {
  return `m/84'/${coinType(network)}/0'/0`;
}

/** The chain and the index of path, for a table with no room for the account. */
export function chainPath(path: string): string {
  return `…/${path.split('/').slice(-2).join('/')}`;
}

/** An address or a public key with both ends kept. */
export function middleCut(value: string): string {
  return shortId(value, 7);
}

export type HdEntry = {
  path: string;
  address: string;
  publicKey: string;
  privateKey: string;
  /** Null when the wallet did not read the use of the key. */
  used: boolean | null;
  balanceSats: bigint | null;
};

export function toEntries(keys: ExploredKey[]): HdEntry[] {
  return keys.map((k) => ({
    path: k.path,
    address: k.address,
    publicKey: k.publicKey,
    privateKey: k.wif,
    used: k.useKnown ? k.used : null,
    balanceSats: k.useKnown ? k.balanceSats : null,
  }));
}

export function withoutUse(entries: HdEntry[]): HdEntry[] {
  return entries.map((e) => ({ ...e, used: null, balanceSats: null }));
}

export type KeyRow = { label: string; value: string; secret: boolean };

export type MasterKeys = { seedHex: string; xprv: string; xpub: string; bip47PaymentCode: string; watchDescriptor: string };

export const noKeys: MasterKeys = { seedHex: '', xprv: '', xpub: '', bip47PaymentCode: '', watchDescriptor: '' };

export function masterKeys(res: ExploreSeedResponse): MasterKeys {
  return {
    seedHex: res.seedHex,
    xprv: res.xprv,
    xpub: res.xpub,
    bip47PaymentCode: res.bip47PaymentCode,
    watchDescriptor: res.watchDescriptor,
  };
}

export function keyRows(keys: MasterKeys): KeyRow[] {
  return [
    { label: 'BIP47 Payment Code', value: keys.bip47PaymentCode, secret: false },
    { label: 'Master Seed', value: keys.seedHex, secret: true },
    { label: 'XPRIV', value: keys.xprv, secret: true },
    { label: 'XPUB', value: keys.xpub, secret: false },
    { label: 'Watch Descriptor', value: keys.watchDescriptor, secret: false },
  ];
}

export function displayKey(value: string, secret: boolean, hideSecrets: boolean): string {
  return secret && hideSecrets && value !== '' ? hiddenKey + hiddenKey : value;
}

/** True when the web gate refused the wallet password. */
export function isPasswordRefusal(err: unknown): boolean {
  return ConnectError.from(err).code === Code.PermissionDenied;
}
