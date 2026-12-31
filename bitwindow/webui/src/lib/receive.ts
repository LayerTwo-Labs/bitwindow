'use client';

import { type Client, Code, ConnectError } from '@connectrpc/connect';
import { useQuery } from '@tanstack/react-query';
import { type AddressBookEntry, type BitwindowdService, Direction } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { AddressType, type ReceiveAddress, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { keys } from '@/lib/queries';
import { useClient } from '@/lib/rpc';

/** The label of the book entry that holds the BIP47 payment code of the wallet. */
export const paymentCodeLabel = 'BIP47 Payment Code';

/** The type of an address from its encoding. A script address has no type. */
export function addressTypeOf(address: string): AddressType {
  if (/^(bc|tb|bcrt)1p/i.test(address)) {
    return AddressType.TAPROOT;
  }
  if (/^(bc|tb|bcrt)1q/i.test(address)) {
    return AddressType.SEGWIT;
  }
  if (/^[1mn]/.test(address)) {
    return AddressType.LEGACY;
  }
  return AddressType.UNSPECIFIED;
}

/** The name of an address type and its encoding, such as "Native SegWit" and "bech32". */
export function addressTypeText(type: AddressType, address: string): { name: string; detail: string } {
  if (type === AddressType.UNSPECIFIED && /^[23]/.test(address)) {
    return { name: 'Pay to Script Hash', detail: `${address[0]}…` };
  }
  if (type === AddressType.TAPROOT || (type === AddressType.UNSPECIFIED && /^(bc|tb|bcrt)1p/i.test(address))) {
    return { name: 'Taproot', detail: 'bech32m' };
  }
  if (type === AddressType.LEGACY) {
    return { name: 'Legacy', detail: '1…' };
  }
  return { name: 'Native SegWit', detail: 'bech32' };
}

/** Which addresses the Addresses list shows. */
export type AddressKind = 'all' | 'receive' | 'change';

export const addressKinds: { value: AddressKind; label: string }[] = [
  { value: 'all', label: 'All Types' },
  { value: 'receive', label: 'Receive' },
  { value: 'change', label: 'Change' },
];

export type AddressSort = 'last_used_at' | 'address' | 'path' | 'type' | 'chain' | 'label' | 'balance';

export const addressSortLabels: { column: AddressSort; label: string }[] = [
  { column: 'last_used_at', label: 'Last Used' },
  { column: 'address', label: 'Address' },
  { column: 'path', label: 'Path' },
  { column: 'type', label: 'Type' },
  { column: 'chain', label: 'Change' },
  { column: 'label', label: 'Label' },
  { column: 'balance', label: 'Balance' },
];

/** Unix seconds of the last use of address, or 0 for an address with no use. */
export function lastUsedSeconds(address: ReceiveAddress): bigint {
  return address.lastUsedAt?.seconds ?? 0n;
}

function compare<T extends string | bigint>(a: T, b: T): number {
  return a < b ? -1 : a > b ? 1 : 0;
}

/** addresses of kind that match query, sorted by column. Addresses with no use go last when sorted by use. */
export function sortReceiveAddresses(
  addresses: ReceiveAddress[],
  {
    query,
    kind,
    column,
    ascending,
    balances,
  }: { query: string; kind: AddressKind; column: AddressSort; ascending: boolean; balances: Map<string, bigint> },
): ReceiveAddress[] {
  const search = query.trim().toLowerCase();
  const value = (a: ReceiveAddress): string | bigint => {
    switch (column) {
      case 'address':
        return a.address;
      case 'path':
        return a.derivationPath;
      case 'type':
        return addressTypeText(addressTypeOf(a.address), a.address).name;
      case 'chain':
        return a.isChange ? 'Change' : 'Receive';
      case 'label':
        return a.label;
      case 'balance':
        return balances.get(a.address) ?? 0n;
      case 'last_used_at':
        return lastUsedSeconds(a);
    }
  };
  return addresses
    .filter((a) => kind === 'all' || (kind === 'change') === a.isChange)
    .filter((a) => !search || a.address.toLowerCase().includes(search) || a.label.toLowerCase().includes(search))
    .sort((a, b) => {
      if (column === 'last_used_at') {
        const used = [lastUsedSeconds(a) !== 0n, lastUsedSeconds(b) !== 0n];
        if (used[0] !== used[1]) {
          return used[0] ? -1 : 1;
        }
      }
      const order = compare(value(a), value(b)) || compare(a.address, b.address);
      return ascending ? order : -order;
    });
}

/** The receive and change addresses of the active wallet. */
export function useReceiveAddresses(walletId: string) {
  const wallet = useClient(WalletManagerService);
  return useQuery({
    queryKey: [...keys.addresses, 'list', walletId],
    queryFn: async () => (await wallet.listReceiveAddresses({})).addresses,
    enabled: walletId !== '',
  });
}

/** The payment code when the book has no receive entry for it yet, else an empty string. */
export function missingPaymentCode(entries: AddressBookEntry[], paymentCode: string): string {
  return paymentCode && !entries.some((e) => e.direction === Direction.RECEIVE && e.address === paymentCode)
    ? paymentCode
    : '';
}

/** Saves label for a wallet address. A payment code that entries lack gets its own entry. */
export async function saveReceiveLabel(
  bitwindowd: Client<typeof BitwindowdService>,
  address: string,
  label: string,
  entries: AddressBookEntry[],
  walletPaymentCode: string,
): Promise<void> {
  await bitwindowd.createAddressBookEntry({ label, address, direction: Direction.RECEIVE });
  const paymentCode = missingPaymentCode(entries, walletPaymentCode);
  if (!paymentCode) {
    return;
  }
  try {
    await bitwindowd.createAddressBookEntry({ label: paymentCodeLabel, address: paymentCode, direction: Direction.RECEIVE });
  } catch (err) {
    // A same-seed wallet already holds the payment code.
    if (ConnectError.from(err).code !== Code.FailedPrecondition) {
      throw err;
    }
  }
}
