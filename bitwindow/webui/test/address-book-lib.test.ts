import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { AddressBookEntrySchema, Direction, ImportLabelsResponseSchema } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import {
  bookRows,
  canSaveToBook,
  entryName,
  importSummary,
  labelsFileName,
  receiveLabels,
  sendEntries,
} from '@/lib/address-book';

const entry = (id: number, label: string, address: string, direction = Direction.SEND) =>
  create(AddressBookEntrySchema, { id: BigInt(id), label, address, direction });

const entries = [
  entry(1, 'Carol', 'bcrt1qccc'),
  entry(2, 'alice', 'bcrt1qaaa'),
  entry(3, 'Bob', 'bcrt1qbbb'),
  entry(4, 'Savings', 'bcrt1qsss', Direction.RECEIVE),
  entry(5, '', 'bcrt1qnnn', Direction.RECEIVE),
];

describe('bookRows', () => {
  it('keeps one direction and sorts by label', () => {
    const rows = bookRows(entries, Direction.SEND, '', { column: 'label', ascending: true });
    expect(rows.map((e) => e.label)).toEqual(['Bob', 'Carol', 'alice']);
    expect(bookRows(entries, Direction.RECEIVE, '', { column: 'label', ascending: true }).map((e) => e.id)).toEqual([
      5n,
      4n,
    ]);
  });

  it('sorts by address in both orders', () => {
    const rows = bookRows(entries, Direction.SEND, '', { column: 'address', ascending: false });
    expect(rows.map((e) => e.address)).toEqual(['bcrt1qccc', 'bcrt1qbbb', 'bcrt1qaaa']);
  });

  it('finds a label or an address with no case', () => {
    const sort = { column: 'label', ascending: true } as const;
    expect(bookRows(entries, Direction.SEND, ' CAR ', sort).map((e) => e.id)).toEqual([1n]);
    expect(bookRows(entries, Direction.SEND, 'qbb', sort).map((e) => e.id)).toEqual([3n]);
    expect(bookRows(entries, Direction.SEND, 'savings', sort)).toEqual([]);
  });
});

describe('sendEntries', () => {
  it('keeps the send entries in label order', () => {
    expect(sendEntries(entries).map((e) => e.id)).toEqual([3n, 1n, 2n]);
  });
});

describe('canSaveToBook', () => {
  it('refuses an empty address and a saved send address', () => {
    expect(canSaveToBook(entries, '  ')).toBe(false);
    expect(canSaveToBook(entries, ' bcrt1qaaa ')).toBe(false);
    expect(canSaveToBook(entries, 'bcrt1qsss')).toBe(true);
    expect(canSaveToBook(entries, 'bcrt1qnew')).toBe(true);
  });
});

describe('receiveLabels', () => {
  it('gives the first receive label of each address', () => {
    const labels = receiveLabels([...entries, entry(6, 'Later', 'bcrt1qsss', Direction.RECEIVE)]);
    expect([...labels]).toEqual([['bcrt1qsss', 'Savings']]);
  });
});

describe('entryName', () => {
  it('uses the address when the label is empty', () => {
    expect(entryName(entries[0])).toBe('Carol');
    expect(entryName(entries[4])).toBe('bcrt1qnnn');
  });
});

describe('labelsFileName', () => {
  it('names the export after the local day', () => {
    expect(labelsFileName(new Date(2026, 0, 5, 23, 59))).toBe('bitwindow-labels-2026-01-05.jsonl');
  });
});

describe('importSummary', () => {
  it('adds the three imported counts', () => {
    const res = create(ImportLabelsResponseSchema, {
      importedAddresses: 2n,
      importedTransactions: 3n,
      importedOutputs: 1n,
      skipped: 4n,
    });
    expect(importSummary(res)).toBe('Imported 6 labels, skipped 4');
  });
});
