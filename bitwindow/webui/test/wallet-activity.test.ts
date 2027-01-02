import { describe, expect, it } from 'vitest';
import type { L1Tx } from '@/lib/l1';
import type { WalletTx } from '@/lib/wallet/types';
import {
  entryDetail,
  filterEntries,
  groupEntries,
  l1Entries,
  paidSats,
  sortEntries,
  transactionPrimary,
} from '@/lib/wallet-activity';

const now = new Date(2026, 11, 28, 12, 0);

function tx(txid: string, more: Partial<L1Tx> = {}): L1Tx {
  return {
    txid,
    netSats: 0n,
    feeSats: 0n,
    confirmations: 3,
    maturity: 0,
    time: now,
    blockHeight: 100,
    address: `addr-${txid}`,
    label: '',
    note: '',
    depositSlot: null,
    depositAddress: '',
    depositSats: 0n,
    bmmSlot: null,
    mining: false,
    abandoned: false,
    notInMempool: false,
    warning: '',
    ...more,
  };
}

function wtx(txid: string, amountSats: bigint, time: Date | null): WalletTx {
  return {
    txid,
    chain: 'l1',
    amountSats,
    blockHeight: time ? 100 : undefined,
    time: time ? Math.floor(time.getTime() / 1000) : undefined,
    confirmed: time !== null,
  };
}

const yesterday = new Date(2026, 11, 27, 9, 0);
const txs = [
  wtx('a', 5000n, now),
  wtx('b', -2000n, yesterday),
  wtx('c', -1000n, null),
  wtx('d', -300n, new Date(2026, 9, 21, 9, 0)),
];
const history = new Map([
  ['a', tx('a')],
  ['b', tx('b', { note: 'Rent' })],
  ['c', tx('c', { confirmations: 0, depositSlot: 9 })],
  ['d', tx('d', { bmmSlot: 2 })],
]);

describe('l1Entries', () => {
  const entries = l1Entries(txs, history, [], new Set());

  it('names each transaction by its note, its kind or its direction', () => {
    expect(entries.map((e) => [e.title, e.type, e.pending])).toEqual([
      ['Received', 'received', false],
      ['Rent', 'sent', false],
      ['Deposited to Thunder', 'deposit', true],
      ['BMM Bid', 'sent', false],
    ]);
  });

  it('says a pending row waits for confirmation, and a confirmed row shows its time', () => {
    const pending = l1Entries([wtx('p', -1000n, null)], new Map([['p', tx('p', { confirmations: 0 })]]), [], new Set());
    expect(entryDetail(pending[0], now)).toBe('Waiting for confirmation');
    expect(entryDetail(entries[0], now)).not.toContain('confirmation');
  });

  it('names a deposit by its sidechain, finds it by that name, and keeps its slot for the chain icon', () => {
    const deposit = entries.find((e) => e.id === 'tx:c');
    expect(deposit).toMatchObject({ title: 'Deposited to Thunder', slot: 9, crossChain: true });
    expect(entries.filter((e) => e.slot !== null)).toHaveLength(1);
    expect(filterEntries(entries, { query: 'deposited to thunder', type: null, period: 'all', now }).map((e) => e.id)).toEqual(['tx:c']);
  });

  it('puts the pending rows first, then groups the rest by day and month', () => {
    expect(groupEntries(entries, now).map(([heading, rows]) => [heading, rows.map((e) => e.id)])).toEqual([
      ['Pending', ['tx:c']],
      ['Today', ['tx:a']],
      ['Yesterday', ['tx:b']],
      ['October', ['tx:d']],
    ]);
  });

  it('filters by type and finds a row by its note or a signed amount', () => {
    const find = (query: string) => filterEntries(entries, { query, type: null, period: 'all', now }).map((e) => e.id);
    expect(filterEntries(entries, { query: '', type: 'deposit', period: 'all', now }).map((e) => e.id)).toEqual(['tx:c']);
    expect(find('rent')).toEqual(['tx:b']);
    expect(find('+5000')).toEqual(['tx:a']);
    expect(find('-2000')).toEqual(['tx:b']);
  });

  it('sorts by amount, and keeps rows with no time last by date', () => {
    expect(sortEntries(entries, 'amount', false).map((e) => e.id)).toEqual(['tx:a', 'tx:b', 'tx:c', 'tx:d']);
    expect(sortEntries(entries, 'date', false).map((e) => e.id)).toEqual(['tx:a', 'tx:b', 'tx:d', 'tx:c']);
  });
});

describe('wallet activity helpers', () => {
  it('takes the fee out of a payment', () => {
    expect(paidSats(-1200n, 200n)).toBe(1000n);
    expect(paidSats(-150n, 200n)).toBe(150n);
    expect(paidSats(700n, 0n)).toBe(700n);
  });

  it('offers Send Again for a dropped transaction and Bump Fee for an own pending one', () => {
    expect(transactionPrimary(tx('x', { notInMempool: true }), false)).toBe('sendAgain');
    expect(transactionPrimary(tx('x', { confirmations: 0 }), true)).toBe('bumpFee');
    expect(transactionPrimary(tx('x', { confirmations: 0 }), false)).toBeNull();
    expect(transactionPrimary(tx('x', { confirmations: 0, abandoned: true }), true)).toBeNull();
    expect(transactionPrimary(tx('x', { confirmations: 0, netSats: -5000n }), true)).toBe('bumpFee');
    expect(transactionPrimary(tx('x', { confirmations: 0, netSats: 5000n }), true)).toBeNull();
  });
});
