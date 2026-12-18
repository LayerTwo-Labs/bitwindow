import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { WithdrawalBundleSchema } from '@/gen/drivechain/v1/drivechain_pb';
import {
  type ActivityItem,
  activityCsvHeader,
  activityCsvRows,
  activityGroup,
  activityTitle,
  bundleOutpointIds,
  csvTime,
  filterActivity,
  groupActivity,
  mergeActivity,
  moveSteps,
  outpointId,
  paidWithdrawals,
  type SidechainHistory,
  shortMiddle,
  unpaidWithdrawals,
  type Withdrawal,
  withdrawalFacts,
} from '@/lib/activity';
import { shortId } from '@/lib/format';
import type { L1Tx } from '@/lib/l1';

const consensus = `${'00'.repeat(31)}ff`;
const m6id = `ff${'00'.repeat(31)}`;
const now = new Date(2026, 11, 17, 18, 0, 0);

function l1(over: Partial<L1Tx>): L1Tx {
  return {
    txid: 'a'.repeat(64),
    netSats: 0n,
    feeSats: 0n,
    confirmations: 3,
    maturity: 0,
    time: new Date(2026, 11, 17, 12, 0, 0),
    blockHeight: 100,
    address: '',
    label: '',
    note: '',
    depositSlot: null,
    depositAddress: '',
    bmmSlot: null,
    mining: false,
    abandoned: false,
    notInMempool: false,
    warning: '',
    ...over,
  };
}

const withdrawal = (over: Partial<Withdrawal> = {}): Withdrawal => ({
  outpoint: 'w1:0',
  mainAddress: 'bc1own',
  valueSats: 500n,
  mainFeeSats: 10n,
  paidIn: null,
  ...over,
});

function thunder(over: Partial<SidechainHistory> = {}): SidechainHistory {
  return { key: 'thunder', name: 'Thunder', slot: 9, transactions: [], withdrawals: [], live: true, ...over };
}

const chainName = (slot: number) => `Sidechain ${slot}`;

describe('node JSON', () => {
  it('names each outpoint kind', () => {
    expect(outpointId({ Regular: { txid: 't', vout: 1 } })).toBe('t:1');
    expect(outpointId({ Coinbase: { merkle_root: 'm', vout: 0 } })).toBe('m:0');
    expect(outpointId({ Deposit: 'd:2' })).toBe('d:2');
    expect(outpointId({ UnsuccessfulWithdrawal: { m6id: 'x', vout: 3 } })).toBe('x:3');
    expect(() => outpointId({ Other: {} })).toThrow('unknown outpoint kind: Other');
    expect(() => outpointId('t:0')).toThrow('not an object');
  });

  it('reads the withdrawals in the wallet UTXOs', () => {
    const json = JSON.stringify([
      { outpoint: { Regular: { txid: 'v', vout: 0 } }, output: { address: 'a', content: { Value: 100 } } },
      {
        outpoint: { Regular: { txid: 'w', vout: 1 } },
        output: { address: 'a', content: { Withdrawal: { value: 500, main_fee: 10, main_address: 'bc1x' } } },
      },
    ]);
    expect(unpaidWithdrawals(json)).toEqual([{ outpoint: 'w:1', mainAddress: 'bc1x', valueSats: 500n, mainFeeSats: 10n, paidIn: null }]);
    expect(unpaidWithdrawals('')).toEqual([]);
    expect(() => unpaidWithdrawals('{}')).toThrow('not a list');
    expect(() => unpaidWithdrawals('[1]')).toThrow('not an {outpoint, output} pair');
  });

  it('reads the paid withdrawals in the spent outputs', () => {
    const paid = {
      output: { content: { Withdrawal: { value: 700, main_fee: 10, main_address: 'bc1x' } } },
      inpoint: { Withdrawal: { m6id: m6id, vout: 0 } },
    };
    const json = JSON.stringify([
      [{ Regular: { txid: 'p', vout: 0 } }, paid],
      { outpoint: { Regular: { txid: 'q', vout: 1 } }, output: paid },
      { outpoint: { Regular: { txid: 'v', vout: 0 } }, output: { output: { content: { Value: 100 } }, inpoint: { Regular: { txid: 'x', vin: 0 } } } },
      [{ Regular: { txid: 'r', vout: 0 } }, { ...paid, inpoint: { Regular: { txid: 'x', vin: 1 } } }],
    ]);
    expect(paidWithdrawals(json)).toEqual([
      { outpoint: 'p:0', mainAddress: 'bc1x', valueSats: 700n, mainFeeSats: 10n, paidIn: m6id },
      { outpoint: 'q:1', mainAddress: 'bc1x', valueSats: 700n, mainFeeSats: 10n, paidIn: m6id },
    ]);
    expect(paidWithdrawals('')).toEqual([]);
    expect(() => paidWithdrawals('{}')).toThrow('not a list');
    expect(() => paidWithdrawals('[1]')).toThrow('not an {outpoint, output} pair');
    expect(() => paidWithdrawals('[[{"Regular":{"txid":"p","vout":0}},{}]]')).toThrow('has no output');
  });

  it('reads the outpoints of the pending bundle', () => {
    expect(bundleOutpointIds('')).toEqual(new Set());
    expect(bundleOutpointIds('null')).toEqual(new Set());
    const bundle = JSON.stringify({ spend_utxos: [[{ Regular: { txid: 'w', vout: 1 } }, {}]] });
    expect(bundleOutpointIds(bundle)).toEqual(new Set(['w:1']));
    expect(() => bundleOutpointIds('{}')).toThrow('no spend_utxos list');
    expect(() => bundleOutpointIds('{"spend_utxos":[[1]]}')).toThrow('not an [outpoint, output] pair');
  });
});

describe('withdrawalFacts', () => {
  const votes = (id: string) => (id === consensus ? 3 : null);

  it('waits for a bundle when the node bundled nothing', () => {
    const [facts] = withdrawalFacts({ mine: [withdrawal()], proposed: new Set(), proposedM6id: null, bundles: [], votes, threshold: 5 });
    expect(facts).toMatchObject({ bundleId: null, bundleStatus: null, votes: null, voteThreshold: 5 });
  });

  it('joins the mainchain bundle in either byte order', () => {
    const bundles = [create(WithdrawalBundleSchema, { m6id: consensus, status: 'pending', blockHeight: 304 })];
    const [facts] = withdrawalFacts({
      mine: [withdrawal()],
      proposed: new Set(['w1:0']),
      proposedM6id: m6id,
      bundles,
      votes,
      threshold: 5,
    });
    expect(facts).toMatchObject({ bundleId: m6id, bundleStatus: 'pending', bundleHeight: 304, votes: 3 });
  });

  it('joins a paid withdrawal with the bundle that paid it', () => {
    const bundles = [create(WithdrawalBundleSchema, { m6id: consensus, status: 'succeeded', blockHeight: 300 })];
    const [facts] = withdrawalFacts({
      mine: [withdrawal({ paidIn: m6id })],
      proposed: new Set(),
      proposedM6id: null,
      bundles,
      votes,
      threshold: 5,
    });
    expect(facts).toMatchObject({ bundleId: m6id, bundleStatus: 'paidOut', bundleHeight: 300 });
  });

  it('keeps a proposed bundle the mainchain does not know yet as pending', () => {
    const [facts] = withdrawalFacts({
      mine: [withdrawal()],
      proposed: new Set(['w1:0']),
      proposedM6id: m6id,
      bundles: [],
      votes,
      threshold: 5,
    });
    expect(facts).toMatchObject({ bundleId: m6id, bundleStatus: 'pending', bundleHeight: null, votes: null });
  });
});

describe('mergeActivity', () => {
  it('waits for the sidechain to credit a deposit', () => {
    const tx = l1({ depositSlot: 9, netSats: -2_000n, feeSats: 100n, depositAddress: 's9_x' });
    const [item] = mergeActivity({ bitcoin: [tx], sidechains: [thunder()], ownAddresses: null, chainName });
    expect(item).toMatchObject({
      kind: 'deposit',
      status: 'Waits for Thunder',
      statusDetail: '3 confirmations',
      pending: true,
      amountSats: 1_900n,
      toAccountName: 'Thunder',
      address: 's9_x',
    });
    expect(activityTitle(item)).toBe('Deposit to Thunder');
  });

  it('confirms a credited deposit', () => {
    const tx = l1({ depositSlot: 9, netSats: -2_000n, feeSats: 100n });
    const credit = { txid: tx.txid, amountSats: 1_800n, feeSats: 0n, confirmations: 4, time: null };
    const [item] = mergeActivity({
      bitcoin: [tx],
      sidechains: [thunder({ transactions: [credit] })],
      ownAddresses: null,
      chainName,
    });
    expect(item).toMatchObject({ status: 'Confirmed', statusDetail: '4 blocks', pending: false, amountSats: 1_800n });
  });

  it('names a deposit to a sidechain that does not run by its slot', () => {
    const tx = l1({ depositSlot: 13, netSats: -2_000n, feeSats: 100n });
    const [item] = mergeActivity({ bitcoin: [tx], sidechains: [], ownAddresses: null, chainName });
    expect(item).toMatchObject({ status: 'Confirmed', toAccountName: 'Sidechain 13', pending: false });
  });

  it('shows the bundle votes of a withdrawal and where it goes', () => {
    const facts = {
      ...withdrawal({ mainAddress: 'bc1other' }),
      bundleId: m6id,
      bundleStatus: 'pending' as const,
      bundleHeight: 304,
      votes: 3,
      voteThreshold: 5,
    };
    const [item] = mergeActivity({
      bitcoin: [],
      sidechains: [thunder({ withdrawals: [facts] })],
      ownAddresses: new Set(['bc1own']),
      chainName,
    });
    expect(item).toMatchObject({ kind: 'withdrawal', status: 'In bundle', statusDetail: '3 / 5 votes', toAccount: null });
    expect(activityTitle(item)).toBe('Withdrawal');
    expect(moveSteps(item).map((s) => [s.title, s.state])).toEqual([
      ['Requested on Thunder', 'current'],
      [`In bundle ${shortId(m6id)}`, 'done'],
      ['Votes: 3 of 5', 'current'],
      ['Paid out to bc1other', 'next'],
    ]);
  });

  it('matches a paid bundle with the payout to the wallet', () => {
    const facts = {
      ...withdrawal({ mainAddress: 'bc1own' }),
      bundleId: m6id,
      bundleStatus: 'paidOut' as const,
      bundleHeight: 304,
      votes: null,
      voteThreshold: 5,
    };
    const payout = l1({ txid: 'b'.repeat(64), netSats: 500n, address: 'bc1own' });
    const items = mergeActivity({
      bitcoin: [payout],
      sidechains: [thunder({ withdrawals: [facts] })],
      ownAddresses: new Set(['bc1own']),
      chainName,
    });
    expect(items).toHaveLength(1);
    expect(items[0]).toMatchObject({ status: 'Paid out', pending: false, toAccount: 'bitcoin' });
    expect(activityTitle(items[0])).toBe('Withdrawal to Bitcoin');
  });
});

describe('groups, filters and CSV', () => {
  const at = (day: number) => new Date(2026, 11, day, 10, 0, 0);
  const item = (id: string, time: Date | null, over: Partial<ActivityItem> = {}): ActivityItem => ({
    id,
    kind: 'deposit',
    txid: id,
    account: 'bitcoin',
    accountName: 'Bitcoin',
    toAccount: 'thunder',
    toAccountName: 'Thunder',
    amountSats: 100n,
    time,
    pending: false,
    status: 'Confirmed',
    statusDetail: '1 block',
    tone: 'success',
    note: '',
    address: 's9_x',
    feeSats: 1n,
    mainchainFeeSats: 0n,
    withdrawal: null,
    confirmations: 1,
    creditConfirmations: 1,
    slot: 9,
    ...over,
  });

  it('names the group of a day', () => {
    expect(activityGroup(at(17), now)).toBe('Today');
    expect(activityGroup(at(16), now)).toBe('Yesterday');
    expect(activityGroup(new Date(2026, 9, 1), now)).toBe('October');
    expect(activityGroup(new Date(2025, 9, 1), now)).toBe('October 2025');
    expect(activityGroup(null, now)).toBe('Today');
  });

  it('puts pending rows first', () => {
    const lines = groupActivity([item('old', at(16)), item('new', at(17)), item('wait', at(10), { pending: true })], now);
    expect(lines.map((l) => l.heading ?? l.item?.id)).toEqual(['Pending', 'wait', 'Today', 'new', 'Yesterday', 'old']);
  });

  it('filters by slot, kind, period and text', () => {
    const items = [
      item('a', at(17)),
      item('b', new Date(2026, 9, 1), { kind: 'withdrawal', slot: 2, note: 'rent', toAccount: null }),
    ];
    const base = { slot: null, kind: null, period: 'all' as const, query: '', now };
    expect(filterActivity(items, base).map((i) => i.id)).toEqual(['a', 'b']);
    expect(filterActivity(items, { ...base, slot: 2 }).map((i) => i.id)).toEqual(['b']);
    expect(filterActivity(items, { ...base, kind: 'deposit' }).map((i) => i.id)).toEqual(['a']);
    expect(filterActivity(items, { ...base, period: '7d' }).map((i) => i.id)).toEqual(['a']);
    expect(filterActivity(items, { ...base, query: 'RENT' }).map((i) => i.id)).toEqual(['b']);
  });

  it('writes one CSV row per item', () => {
    expect(activityCsvHeader).toHaveLength(9);
    expect(csvTime(new Date(2026, 0, 2, 3, 4, 5))).toBe('2026-01-02 03:04:05');
    const out = item('w', at(17), { kind: 'withdrawal', toAccount: null, status: 'Paid out', statusDetail: '' });
    expect(activityCsvRows([out])).toEqual([
      ['2026-12-17 10:00:00', 'Withdrawal', 'Bitcoin', 'Paid out', 'w', 's9_x', '-100', '1', ''],
    ]);
  });

  it('shortens a long address in the middle', () => {
    expect(shortMiddle('short')).toBe('short');
    expect(shortMiddle('bc1qxyzxyzxyzxyzxyzxyz1234')).toBe('bc1qxyzxyz…1234');
  });
});
