import type { ServiceImpl } from '@connectrpc/connect';
import type { AddressBookEntry, BitwindowdService, TransactionNote } from '@/gen/bitwindowd/v1/bitwindowd_pb';

/** A bitwindowd that holds the given notes and address book, and keeps the book stream open. */
export function notesAndBook(
  notes: Pick<TransactionNote, 'txid' | 'note'>[] = [],
  entries: AddressBookEntry[] = [],
): Partial<ServiceImpl<typeof BitwindowdService>> {
  return {
    listTransactionNotes: () => ({ notes }),
    listAddressBook: () => ({ entries }),
    async *watchAddressBook(_req, ctx) {
      await new Promise((resolve) => ctx.signal.addEventListener('abort', resolve));
    },
  };
}
