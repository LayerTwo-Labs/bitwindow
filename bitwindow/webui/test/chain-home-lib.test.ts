import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { CoinSchema, Kind, TransactionSchema } from '@/gen/explorer/v1/explorer_pb';
import { SidechainDepositSchema } from '@/gen/walletmanager/v1/walletmanager_pb';
import type { ChainWalletTx } from '@/lib/chain-api';
import {
  type ChainEntry,
  chainEntries,
  chainEntryDetail,
  chainEntryIcon,
  chainEntryTitle,
  chainReceiptSteps,
  chainReceiptTitle,
  firstChainEntries,
  groupChainEntries,
  paidSats,
} from '@/lib/chain-home';

const now = new Date(2026, 11, 28, 15, 0);
const tx = (over: Partial<ChainWalletTx>): ChainWalletTx => ({
  txid: 'a'.repeat(64),
  valueSats: 1000n,
  feeSats: 0n,
  blockHeight: 0,
  blockTime: 0n,
  confirmed: false,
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
  ...over,
});
const base = { deposits: [], bundleTxids: new Set<string>(), tipHeight: 0, blockTimes: new Map(), hasHistory: true };

describe('chainEntries', () => {
  it('marks a deposit, a withdrawal and a payment, newest first', () => {
    const rows = chainEntries({
      ...base,
      txs: [
        tx({ txid: 'd', confirmed: true, blockHeight: 10, blockTime: 100n }),
        tx({ txid: 'w', valueSats: -5000n, confirmed: true, blockHeight: 11, blockTime: 200n }),
        tx({ txid: 's', valueSats: -2000n, feeSats: 100n }),
      ],
      lookups: [
        null,
        create(TransactionSchema, { kind: Kind.WITHDRAWAL, outputs: [create(CoinSchema, { mainAddress: 'bc1main' })] }),
        null,
      ],
      deposits: [create(SidechainDepositSchema, { txid: 'd', destination: 's9_x' })],
      tipHeight: 12,
    });
    expect(rows.map((r) => [r.txid, r.kind, r.address, r.confirmations])).toEqual([
      ['s', 'out', '', null],
      ['w', 'withdrawal', 'bc1main', 2],
      ['d', 'deposit', 's9_x', 3],
    ]);
  });

  it('lists the deposits of a chain with no history', () => {
    const [row] = chainEntries({
      ...base,
      hasHistory: false,
      txs: [],
      lookups: [],
      deposits: [create(SidechainDepositSchema, { txid: 'd', amountSats: 500n, droppedAt: '2026-12-01' })],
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
});
