import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { CoinSchema, Kind, TransactionSchema } from '@/gen/explorer/v1/explorer_pb';
import { SidechainDepositSchema } from '@/gen/walletmanager/v1/walletmanager_pb';
import type { ChainWalletTx } from '@/lib/chain-api';
import {
  type ChainEntry,
  chainEntries,
  chainEntriesCsvRows,
  chainEntryDetail,
  chainEntryIcon,
  chainEntryPending,
  chainEntryTitle,
  chainEntryType,
  chainReceiptSteps,
  chainReceiptTitle,
  filterChainEntries,
  firstChainEntries,
  groupChainEntries,
  paidSats,
  sortChainEntries,
} from '@/lib/chain-home';
import { sidechainConfirmations } from '@/lib/sidechains';

const now = new Date(2026, 11, 28, 15, 0);
const tx = (over: Partial<ChainWalletTx>): ChainWalletTx => ({
  txid: 'a'.repeat(64),
  valueSats: 1000n,
  feeSats: 0n,
  blockHeight: 0,
  blockTime: 0n,
  confirmed: false,
  confirmations: 0,
  ...over,
});
const entry = (over: Partial<ChainEntry>): ChainEntry => ({
  txid: 't',
  kind: 'in',
  sats: 1000n,
  feeSats: 0n,
  time: new Date(2026, 11, 28, 14, 2),
  confirmations: 3,
  confirmed: true,
  address: '',
  dropped: false,
  arriving: null,
  ...over,
});
const dep = `01${'00'.repeat(31)}`;
const depFlipped = `${'00'.repeat(31)}01`;
const base = { deposits: [], bundleTxids: new Set<string>(), blockTimes: new Map(), hasHistory: true, ownAddresses: null };

describe('chainEntries', () => {
  it('marks a deposit, a withdrawal and a payment, newest first', () => {
    const rows = chainEntries({
      ...base,
      txs: [
        tx({ txid: dep, confirmed: true, blockHeight: 10, blockTime: 100n, confirmations: 3 }),
        tx({ txid: 'w', valueSats: -5000n, confirmed: true, blockHeight: 11, blockTime: 200n, confirmations: 2 }),
        tx({ txid: 's', valueSats: -2000n, feeSats: 100n }),
      ],
      lookups: [
        null,
        create(TransactionSchema, { kind: Kind.WITHDRAWAL, outputs: [create(CoinSchema, { mainAddress: 'bc1main' })] }),
        null,
      ],
      deposits: [create(SidechainDepositSchema, { txid: dep, destination: 's9_x' })],
    });
    expect(rows.map((r) => [r.txid, r.kind, r.address, r.confirmations])).toEqual([
      ['s', 'out', '', null],
      ['w', 'withdrawal', 'bc1main', 2],
      [dep, 'deposit', 's9_x', 3],
    ]);
  });

  it('shows a deposit on its way in until the sidechain credits it, with no copy after', () => {
    const deposit = (confirmations: number) =>
      create(SidechainDepositSchema, { txid: dep, slot: 9, amountSats: 40_000n, confirmations, createdAt: '2026-12-28T10:00:00Z' });
    const rows = (confirmations: number, credited: boolean) =>
      chainEntries({
        ...base,
        txs: credited ? [tx({ txid: depFlipped, valueSats: 40_000n, confirmed: true, blockHeight: 12, confirmations: 1 })] : [],
        lookups: credited ? [null] : [],
        deposits: [deposit(confirmations)],
      });

    const [mempool] = rows(0, false);
    expect(mempool).toMatchObject({ kind: 'deposit', sats: 40_000n, confirmed: false, arriving: { slot: 9, name: 'Thunder' } });
    expect(chainEntryTitle(mempool, 'eCash')).toBe('Deposited to Thunder');
    expect(chainEntryDetail(mempool, now)).toBe('Unconfirmed');
    expect(groupChainEntries([mempool], now)[0][0]).toBe('Pending');

    const [onL1] = rows(2, false);
    expect(chainEntryDetail(onL1, now)).toBe('Waits for Thunder');
    expect(chainEntryPending(onL1)).toBe(true);

    const credited = rows(3, true);
    expect(credited).toHaveLength(1);
    expect(credited[0]).toMatchObject({ txid: depFlipped, kind: 'deposit', confirmed: true, arriving: null });
    expect(chainEntryTitle(credited[0], 'eCash')).toBe('Deposit from eCash');
  });

  it('shows no deposit on its way in when it pays another wallet', () => {
    const deposit = (destination: string) =>
      create(SidechainDepositSchema, { txid: dep, slot: 9, amountSats: 40_000n, confirmations: 3, destination });
    const rows = (destination: string) =>
      chainEntries({ ...base, txs: [], lookups: [], deposits: [deposit(destination)], ownAddresses: new Set(['ownAddr']) });
    expect(rows('s9_ownAddr_322ddf')).toHaveLength(1);
    expect(rows('ownAddr')).toHaveLength(1);
    expect(rows('s9_foreignAddr_322ddf')).toEqual([]);
  });

  it('lists the deposits of a chain with no history', () => {
    const [row] = chainEntries({
      ...base,
      hasHistory: false,
      txs: [],
      lookups: [],
      deposits: [create(SidechainDepositSchema, { txid: dep, amountSats: 500n, droppedAt: '2026-12-01' })],
    });
    expect(row).toMatchObject({ kind: 'deposit', sats: 500n, dropped: true, confirmed: false });
    expect(chainEntryDetail(row, now)).toBe('Dropped');
  });
});

describe('chain entry text', () => {
  it('titles and draws each kind', () => {
    expect(chainEntryTitle(entry({ kind: 'deposit' }), 'eCash')).toBe('Deposit from eCash');
    expect(chainEntryTitle(entry({ kind: 'withdrawal' }), 'eCash')).toBe('Withdrawal to eCash');
    expect(chainEntryTitle(entry({ kind: 'out', sats: -1n }), 'eCash')).toBe('Sent');
    expect(chainEntryIcon(entry({ kind: 'deposit' }))).toBe('arrowRightLeft');
    expect(chainEntryIcon(entry({ kind: 'out', sats: -1n }))).toBe('arrowUp');
  });

  it('shows the state, else the time', () => {
    expect(chainEntryDetail(entry({ confirmed: false }), now)).toBe('Unconfirmed');
    expect(chainEntryDetail(entry({ time: null, confirmations: 2 }), now)).toBe('2 blocks');
    expect(chainEntryDetail(entry({}), now)).toBe('14:02');
  });

  it('groups pending rows first, then by day, and cuts at the most rows', () => {
    const groups = groupChainEntries(
      [entry({ txid: 'p', confirmed: false }), entry({ txid: 'a' }), entry({ txid: 'b', time: new Date(2026, 11, 27, 11, 20) })],
      now,
    );
    expect(groups.map(([h, rows]) => [h, rows.map((r) => r.txid)])).toEqual([
      ['Pending', ['p']],
      ['Today', ['a']],
      ['Yesterday', ['b']],
    ]);
    expect(firstChainEntries(groups, 2).map(([h, rows]) => [h, rows.length])).toEqual([
      ['Pending', 1],
      ['Today', 1],
    ]);
  });

  it('titles a receipt by what the wallet paid', () => {
    const sent = entry({ kind: 'out', sats: -1100n, feeSats: 100n, address: 'tx1' });
    expect(paidSats(sent)).toBe(1000n);
    expect(chainReceiptTitle(sent, '1 sat')).toBe('Sent 1 sat to');
    expect(chainReceiptTitle(entry({ kind: 'out', sats: -100n, feeSats: 100n }), '1 sat')).toBe('Paid 1 sat in fees');
    expect(chainReceiptTitle(entry({ kind: 'withdrawal', sats: -1n }), '1 sat')).toBe('Withdrawal of 1 sat');
    expect(chainReceiptTitle(entry({}), '1 sat')).toBe('Received 1 sat');
  });

  it('gives the history of a receipt', () => {
    expect(chainReceiptSteps(entry({ confirmed: false, time: null }), now).map((s) => [s.title, s.detail, s.state])).toEqual([
      ['Seen by Your Node', '', 'done'],
      ['Confirmed', 'Waits for the next block', 'current'],
    ]);
    expect(chainReceiptSteps(entry({ dropped: true, confirmed: false }), now)[1].title).toBe('No Longer in This Wallet');
  });

  it('adds the maturity of a deposit as the third step, and none before the block', () => {
    const steps = (blocks: number | null, confirmed = true) =>
      chainReceiptSteps(entry({ kind: 'deposit', confirmed, confirmations: 4, time: null }), now, blocks).map((s) => [s.title, s.detail, s.state]);
    expect(steps(46)).toEqual([
      ['Seen by Your Node', '', 'done'],
      ['Confirmed', '4 blocks', 'done'],
      ['Maturing', '46 blocks left', 'waiting'],
    ]);
    expect(steps(0)[2]).toEqual(['Matured', 'Ready to spend', 'done']);
    expect(steps(null)).toHaveLength(2);
    expect(steps(46, false)).toHaveLength(2);
  });
});

describe('sidechainConfirmations', () => {
  it('counts from the tip, and is unset without a block or a tip', () => {
    expect(sidechainConfirmations({ confirmed: false, blockHeight: 0 }, 9)).toBe(0);
    expect(sidechainConfirmations({ confirmed: true, blockHeight: 8 }, 9)).toBe(2);
    expect(sidechainConfirmations({ confirmed: true, blockHeight: 0 }, 9)).toBeUndefined();
    expect(sidechainConfirmations({ confirmed: true, blockHeight: 8 }, 0)).toBeUndefined();
  });
});

describe('the Activity page rows', () => {
  const rows = [
    entry({ txid: 'dep', kind: 'deposit', sats: 5000n, address: 's9_dest', time: new Date(2026, 11, 28, 10) }),
    entry({ txid: 'out', kind: 'out', sats: -2100n, feeSats: 100n, address: 'tx1to', time: new Date(2026, 11, 20) }),
    entry({ txid: 'in', kind: 'in', sats: 300n, time: null, confirmed: false, confirmations: null }),
  ];

  it('gives each row its filter type', () => {
    expect(rows.map(chainEntryType)).toEqual(['deposit', 'sent', 'received']);
  });

  it('filters by type, period and search', () => {
    const f = (over: Partial<Parameters<typeof filterChainEntries>[1]>) =>
      filterChainEntries(rows, { query: '', type: null, period: 'all', now, l1: 'eCash', ...over }).map((e) => e.txid);
    expect(f({ type: 'sent' })).toEqual(['out']);
    expect(f({ period: '7d' })).toEqual(['dep']);
    expect(f({ query: 'deposit from' })).toEqual(['dep']);
    expect(f({ query: 'tx1' })).toEqual(['out']);
    expect(f({ query: '-2100' })).toEqual(['out']);
    expect(f({ query: '+2100' })).toEqual([]);
  });

  it('sorts by a column, newest first on a tie', () => {
    expect(sortChainEntries(rows, 'date', false, 'eCash').map((e) => e.txid)).toEqual(['in', 'dep', 'out']);
    expect(sortChainEntries(rows, 'amount', true, 'eCash').map((e) => e.txid)).toEqual(['in', 'out', 'dep']);
    expect(sortChainEntries(rows, 'title', true, 'eCash').map((e) => e.txid)).toEqual(['dep', 'in', 'out']);
  });

  it('writes the rows as CSV', () => {
    const [header, dep, out, pending] = chainEntriesCsvRows(rows, 'eCash', now);
    expect(header[0]).toBe('Date');
    expect(dep.slice(1, 6)).toEqual(['Deposit from eCash', 'Confirmed', 'dep', 's9_dest', '5000']);
    expect(out[6]).toBe('100');
    expect(pending[2]).toBe('Unconfirmed');
  });
});
