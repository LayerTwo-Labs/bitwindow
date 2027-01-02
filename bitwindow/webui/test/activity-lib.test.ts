import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { WithdrawalBundleSchema } from '@/gen/drivechain/v1/drivechain_pb';
import {
  type ActivityItem,
  activityCsvHeader,
  activityCsvRows,
  activityGroup,
  activityTime,
  activityTitle,
  bundleOutpointIds,
  csvTime,
  eventTime,
  groupActivity,
  mergeActivity,
  outpointId,
  paidWithdrawals,
  type SidechainHistory,
  unpaidWithdrawals,
  type Withdrawal,
  withdrawalFacts,
} from '@/lib/activity';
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
    depositSats: 0n,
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
  return { key: 'thunder', name: 'Thunder', slot: 9, transactions: [], withdrawals: [], live: true, ownAddresses: null, ...over };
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
    const tx = l1({ depositSlot: 9, netSats: -2_000n, feeSats: 100n, depositAddress: 's9_x', depositSats: 1_900n });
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

  it('shows only the deposit of a transaction that also pays an address', () => {
    const tx = l1({ depositSlot: 9, netSats: -52_000n, feeSats: 300n, depositAddress: 's9_x', depositSats: 40_000n });
    const [item] = mergeActivity({ bitcoin: [tx], sidechains: [thunder()], ownAddresses: null, chainName });
    expect(item).toMatchObject({ kind: 'deposit', amountSats: 40_000n, feeSats: 300n, toAccountName: 'Thunder' });
  });

  it('does not wait for a credit of a deposit to another wallet', () => {
    const merged = (depositAddress: string) =>
      mergeActivity({
        bitcoin: [l1({ depositSlot: 9, netSats: -2_000n, feeSats: 100n, depositAddress })],
        sidechains: [thunder({ ownAddresses: new Set(['ownAddr']) })],
        ownAddresses: null,
        chainName,
      })[0];
    expect(merged('s9_ownAddr_322ddf')).toMatchObject({ status: 'Waits for Thunder', pending: true });
    expect(merged('s9_foreignAddr_322ddf')).toMatchObject({ status: 'Confirmed', pending: false });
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

  it('confirms a deposit that the sidechain lists in the other byte order', () => {
    const txid = 'b06237a0016a0967cd242e4473db424f754df0384505eb96978d1f1de4d331dc';
    const tx = l1({ txid, depositSlot: 9, netSats: -100_000_200n, feeSats: 200n, confirmations: 2 });
    const merged = (credits: { txid: string }[]) =>
      mergeActivity({
        bitcoin: [tx],
        sidechains: [
          thunder({ transactions: credits.map((c) => ({ ...c, amountSats: 100_000_000n, feeSats: 0n, confirmations: 1, time: null })) }),
        ],
        ownAddresses: null,
        chainName,
      })[0];
    expect(merged([])).toMatchObject({ status: 'Waits for Thunder', pending: true });
    const internal = txid.match(/../g)?.reverse().join('') ?? '';
    expect(merged([{ txid: internal }])).toMatchObject({ status: 'Confirmed', pending: false });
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

  it('writes one CSV row per item', () => {
    expect(activityCsvHeader).toHaveLength(9);
    expect(csvTime(new Date(2026, 0, 2, 3, 4, 5))).toBe('2026-01-02 03:04:05');
    const out = item('w', at(17), { kind: 'withdrawal', toAccount: null, status: 'Paid out', statusDetail: '' });
    expect(activityCsvRows([out])).toEqual([
      ['2026-12-17 10:00:00', 'Withdrawal', 'Bitcoin', 'Paid out', 'w', 's9_x', '-100', '1', ''],
    ]);
  });
});

describe('row times', () => {
  const now = new Date(2026, 11, 28, 15, 0);

  it('gives the age in the first hour, then the clock, then the day', () => {
    expect(eventTime(new Date(2026, 11, 28, 14, 59, 30), now)).toBe('30 seconds ago');
    expect(eventTime(new Date(2026, 11, 28, 14, 56), now)).toBe('4 minutes ago');
    expect(eventTime(new Date(2026, 11, 28, 12, 18), now)).toBe('12:18');
    expect(eventTime(new Date(2026, 11, 27, 12, 18), now)).toBe('Yesterday');
    expect(eventTime(new Date(2026, 11, 9, 12, 18), now)).toBe('9 December');
    expect(eventTime(new Date(2025, 11, 9, 12, 18), now)).toBe('9 December 2025');
  });

  it('gives the clock of yesterday in a row of activity', () => {
    expect(activityTime(new Date(2026, 11, 27, 11, 20), now)).toBe('11:20');
    expect(activityTime(new Date(2026, 10, 2, 11, 20), now)).toBe('2 November');
    expect(activityTime(new Date(2025, 10, 2, 11, 20), now)).toBe('2 November 2025');
  });
});
