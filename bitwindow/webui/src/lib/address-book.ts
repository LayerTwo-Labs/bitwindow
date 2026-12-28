'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import {
  type AddressBookEntry,
  BitwindowdService,
  Direction,
  type ImportLabelsResponse,
} from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { useBitwindowdClient } from '@/lib/rpc';
import { useSharedStream } from '@/lib/stream';

export const addressBookKey = ['addressBook'];

export type BookSort = { column: 'label' | 'address'; ascending: boolean };

/** The entries of one direction that match search, sorted by label or address. */
export function bookRows(
  entries: AddressBookEntry[],
  direction: Direction,
  search: string,
  sort: BookSort,
): AddressBookEntry[] {
  const needle = search.trim().toLowerCase();
  const key = (e: AddressBookEntry) => (sort.column === 'address' ? e.address : e.label);
  return entries
    .filter((e) => e.direction === direction && (!needle || `${e.label} ${e.address}`.toLowerCase().includes(needle)))
    .sort((a, b) => {
      const order = key(a) < key(b) ? -1 : key(a) > key(b) ? 1 : 0;
      return sort.ascending ? order : -order;
    });
}

/** The send entries, in the order of their labels. */
export function sendEntries(entries: AddressBookEntry[]): AddressBookEntry[] {
  return bookRows(entries, Direction.SEND, '', { column: 'label', ascending: true });
}

/** True when address is not empty and no send entry holds it. */
export function canSaveToBook(entries: AddressBookEntry[], address: string): boolean {
  const target = address.trim();
  return target !== '' && !entries.some((e) => e.direction === Direction.SEND && e.address === target);
}

/** The label of each receive address. The first entry with a label wins. */
export function receiveLabels(entries: AddressBookEntry[]): Map<string, string> {
  const labels = new Map<string, string>();
  for (const e of entries) {
    if (e.direction === Direction.RECEIVE && e.label && !labels.has(e.address)) {
      labels.set(e.address, e.label);
    }
  }
  return labels;
}

/** The name the delete question uses: the label, or the address of an entry with no label. */
export function entryName(entry: AddressBookEntry): string {
  return entry.label === '' ? entry.address : entry.label;
}

/** The file name of a label export on the local day of date. */
export function labelsFileName(date: Date): string {
  const two = (n: number) => `${n}`.padStart(2, '0');
  return `bitwindow-labels-${date.getFullYear()}-${two(date.getMonth() + 1)}-${two(date.getDate())}.jsonl`;
}

export function importSummary(res: ImportLabelsResponse): string {
  const imported = res.importedAddresses + res.importedTransactions + res.importedOutputs;
  return `Imported ${imported} labels, skipped ${res.skipped}`;
}

/** The address book of the active wallet. WatchAddressBook keeps it current. */
export function useAddressBook() {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const queryClient = useQueryClient();
  const query = useQuery({
    queryKey: addressBookKey,
    queryFn: async () => (await bitwindowd.listAddressBook({})).entries,
  });
  useSharedStream(
    'watchAddressBook',
    (signal) => bitwindowd.watchAddressBook({}, { signal }),
    (frame) => {
      if (!frame.heartbeat) {
        queryClient.setQueryData(addressBookKey, frame.entries);
      }
    },
  );
  return query;
}
