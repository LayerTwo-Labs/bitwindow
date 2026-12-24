'use client';

import { useQuery } from '@tanstack/react-query';
import { useMemo } from 'react';
import { type AddressBookEntry, BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import type { UnspentOutput } from '@/gen/walletmanager/v1/walletmanager_pb';
import { type PsbtDraft, WalletPsbtService } from '@/gen/walletpsbt/v1/walletpsbt_pb';
import type { L1Tx } from '@/lib/l1';
import { useAddressBook } from '@/lib/address-book';
import { keys, useL1Transactions, useWallets } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';
import { utxoKey } from '@/lib/utxos';

export const labelKeys = {
  notes: (walletId: string) => [...keys.l1, 'notes', walletId],
  allCoinLabels: [...keys.l1, 'coinLabels'],
  coinLabels: (walletId: string) => [...keys.l1, 'coinLabels', walletId],
  drafts: (walletId: string) => [...keys.frozen, 'drafts', walletId],
};

/** The label of each address in the book. The first entry with a label wins. */
export function labelsByAddress(entries: AddressBookEntry[]): Map<string, string> {
  const labels = new Map<string, string>();
  for (const e of entries) {
    if (e.label && !labels.has(e.address)) {
      labels.set(e.address, e.label);
    }
  }
  return labels;
}

/** txs with the note of each transaction and the book label of each address. A row the book holds no label for keeps its own. */
export function withNotesAndLabels(txs: L1Tx[], notes: Map<string, string>, labels: Map<string, string>): L1Tx[] {
  return txs.map((tx) => {
    const note = notes.get(tx.txid) ?? '';
    const label = labels.get(tx.address) ?? tx.label;
    return note === tx.note && label === tx.label ? tx : { ...tx, note, label };
  });
}

/** The label of a coin: its own label, else the label the user gave its address, else the label of the node. */
export function coinLabel(utxo: UnspentOutput, own: Map<string, string>, receiveLabels: Map<string, string>): string {
  return own.get(utxoKey(utxo)) || receiveLabels.get(utxo.address) || utxo.label;
}

export function draftReference(draft: PsbtDraft): string {
  return draft.id.slice(0, 4);
}

export function draftName(draft: PsbtDraft): string {
  return draft.label || `Transaction ${draftReference(draft)}`;
}

/** The name of the saved transaction that waits to spend the coin, or null. */
export function lockingDraftName(drafts: PsbtDraft[], key: string): string | null {
  const draft = drafts.find((d) => d.txid === '' && d.inputs.some((input) => input.toLowerCase() === key));
  return draft ? draftName(draft) : null;
}

/** The text of the note item in a transaction menu. */
export function noteMenuLabel(note: string): string {
  return note ? 'Update Note' : 'Add Note';
}

function useActiveWalletId(): string | undefined {
  return useWallets().data?.activeWalletId;
}

/** The notes of the active wallet, by txid. */
export function useTransactionNotes() {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const walletId = useActiveWalletId();
  const query = useQuery({
    queryKey: labelKeys.notes(walletId ?? ''),
    queryFn: async () =>
      new Map((await bitwindowd.listTransactionNotes({ walletId })).notes.map((n) => [n.txid, n.note])),
    enabled: walletId !== undefined,
  });
  return { ...query, walletId };
}

/** The labels the user gave the coins of the active wallet, by outpoint. */
export function useCoinLabels() {
  const wallet = useBitwindowdClient(WalletService);
  const walletId = useActiveWalletId();
  return useQuery({
    queryKey: labelKeys.coinLabels(walletId ?? ''),
    queryFn: async () => {
      const res = await wallet.getUTXOMetadata({});
      const labels = new Map<string, string>();
      for (const [outpoint, meta] of Object.entries(res.metadata)) {
        if (meta.label) {
          labels.set(outpoint.toLowerCase(), meta.label);
        }
      }
      return labels;
    },
    enabled: walletId !== undefined,
  });
}

/** The saved transactions of the active wallet. */
export function useDrafts() {
  const psbt = useBitwindowdClient(WalletPsbtService);
  const walletId = useActiveWalletId();
  return useQuery({
    queryKey: labelKeys.drafts(walletId ?? ''),
    queryFn: async () => (await psbt.listDrafts({ walletId })).drafts,
    enabled: walletId !== undefined,
  });
}

/** The L1 history with the note of each transaction and the book label of each address. */
export function useL1History() {
  const txs = useL1Transactions();
  const notes = useTransactionNotes();
  const book = useAddressBook();
  const data = useMemo(
    () =>
      txs.data ? withNotesAndLabels(txs.data, notes.data ?? new Map(), labelsByAddress(book.data ?? [])) : undefined,
    [txs.data, notes.data, book.data],
  );
  return {
    data,
    error: txs.error,
    /** A failed read of the notes or the book. The history still shows without them. */
    labelsError: notes.error ?? book.error,
    isPending: txs.isPending || notes.isLoading,
    isSuccess: txs.isSuccess && !notes.isLoading,
    walletId: notes.walletId,
  };
}
