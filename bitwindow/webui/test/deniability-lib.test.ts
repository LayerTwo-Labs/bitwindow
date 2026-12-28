import { create, type MessageInitShape } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { describe, expect, it } from 'vitest';
import { DenialInfoSchema, ExecutedDenialSchema } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { UnspentOutputSchema as BitwindowdUtxoSchema } from '@/gen/wallet/v1/wallet_pb';
import { UnspentOutputSchema } from '@/gen/walletmanager/v1/walletmanager_pb';
import {
  coinsWithoutDenial,
  defaultsText,
  delayText,
  type DenialCoin,
  delaySeconds,
  denialCanControl,
  denialCoin,
  denialDetailStatus,
  denialHopsLabel,
  denialHopTxids,
  denialInputError,
  denialMatches,
  denialNextLabel,
  denialPrimaryAction,
  denialRuns,
  denialSortValue,
  denialStateText,
  denialStatus,
  denialStatusWithHops,
  denialsByOutput,
  denyAllState,
  hopsOf,
  maxHops,
  normalDefaults,
  paranoidDefaults,
  minValueSats,
  payingCoins,
  spreadTargetSizes,
  targetSizes,
  usesDefaults,
} from '@/lib/deniability';

const now = new Date(2026, 11, 18, 12, 0, 0);
const later = (seconds: number) => timestampFromDate(new Date(now.getTime() + seconds * 1000));

function coin(
  valueSats: number,
  info?: Omit<MessageInitShape<typeof DenialInfoSchema>, '$typeName'>,
  output = `${'a'.repeat(64)}:0`,
): DenialCoin {
  const sep = output.lastIndexOf(':');
  return {
    output,
    txid: output.slice(0, sep),
    vout: Number(output.slice(sep + 1)),
    valueSats,
    receivedAt: null,
    denial: info ? create(DenialInfoSchema, { id: 7n, ...info }) : undefined,
  };
}

const ongoing = { numHops: 3, hopsCompleted: 1, nextExecutionTime: later(125 * 60) };

describe('denial fees', () => {
  it('matches the engine minimum and the most hops', () => {
    expect(minValueSats(3)).toBe(3 * 10_546 + 546);
    expect(minValueSats(2, [1_000, 100])).toBe(2 * 10_546 + 546 + 454);
    expect(maxHops(32_184)).toBe(3);
    expect(maxHops(32_183)).toBe(2);
    expect(maxHops(500)).toBe(0);
  });
});

describe('denial state', () => {
  it('names each state as Flutter does', () => {
    expect(denialStatus(coin(1))).toBe('none');
    expect(denialStatusWithHops(coin(1))).toBe('-');
    expect(denialStatusWithHops(coin(1, ongoing))).toBe('Active (1/3)');
    expect(denialDetailStatus(coin(1, ongoing))).toBe('Ongoing (1/3 hops)');
    expect(denialStatusWithHops(coin(1, { ...ongoing, pausedAt: later(0) }))).toBe('Paused (1/3)');
    expect(denialStatusWithHops(coin(1, { ...ongoing, cancelTime: later(0) }))).toBe('Cancelled (1)');
    expect(denialStatusWithHops(coin(1, { numHops: 3, hopsCompleted: 3 }))).toBe('Done (3)');
    expect(denialStatusWithHops(coin(1, { ...ongoing, isChange: true, cancelTime: later(0) }))).toBe('Done (1)');
    expect(
      denialStatus(coin(1, { numHops: 3, hopsCompleted: 3, nextExecutionTime: timestampFromDate(new Date(0)) })),
    ).toBe('completed');
    expect(denialDetailStatus(coin(1))).toBe('No deniability');
  });

  it('picks the actions', () => {
    expect(denialPrimaryAction(coin(1))).toBe('deny');
    expect(denialPrimaryAction(coin(1, ongoing))).toBe('pause');
    expect(denialPrimaryAction(coin(1, { ...ongoing, pausedAt: later(0) }))).toBe('resume');
    expect(denialCanControl(coin(1, { ...ongoing, isChange: true }))).toBe(false);
    expect(denialCanControl(coin(1, { ...ongoing, cancelTime: later(0) }))).toBe(false);
  });

  it('labels hops, the next hop and the hop transactions', () => {
    expect(denialHopsLabel(coin(1))).toBe('0');
    expect(denialHopsLabel(coin(1, ongoing))).toBe('1/3');
    const info = coin(1, ongoing).denial;
    expect(info && denialNextLabel(info, now)).toBe('in 2h05m');
    expect(info && denialNextLabel(info, new Date(now.getTime() + 200 * 60_000))).toBe('now');
    const done = coin(1, { numHops: 2, hopsCompleted: 2 }).denial;
    expect(done && denialNextLabel(done, now)).toBe('-');
    const hops = create(DenialInfoSchema, {
      hopsCompleted: 2,
      executions: ['t1', 't1', 't2', 't3'].map((toTxid) => create(ExecutedDenialSchema, { toTxid })),
    });
    expect(denialHopTxids(hops)).toEqual(['t1', 't2']);
  });

  it('picks the coins for Deny All and its strip text', () => {
    const coins = [
      coin(1),
      coin(1, ongoing),
      coin(1, { ...ongoing, pausedAt: later(0) }),
      coin(1, { ...ongoing, cancelTime: later(0) }),
      coin(1, { numHops: 2, hopsCompleted: 2 }),
      coin(1, { numHops: 2, hopsCompleted: 1, pausedAt: later(0) }),
      coin(1, { numHops: 2, hopsCompleted: 1, isChange: true, pausedAt: later(0) }),
    ];
    expect(coinsWithoutDenial(coins)).toEqual([coins[0], coins[3], coins[4], coins[6]]);
    expect(denyAllState({ coinsRead: false, readError: 'x', utxoCount: 0, withoutDenial: 0 }).text).toBe(
      'Could not read the UTXOs',
    );
    expect(denyAllState({ coinsRead: false, readError: null, utxoCount: 0, withoutDenial: 0 }).text).toBe(
      'Reading the UTXOs',
    );
    expect(denyAllState({ coinsRead: true, readError: null, utxoCount: 0, withoutDenial: 0 }).text).toBe(
      'This wallet has no UTXOs to deny',
    );
    expect(denyAllState({ coinsRead: true, readError: null, utxoCount: 2, withoutDenial: 0 }).text).toBe(
      'All UTXOs already have active deniability',
    );
    expect(denyAllState({ coinsRead: true, readError: null, utxoCount: 2, withoutDenial: 2 })).toEqual({
      text: 'Click here to start deniability on all 2 UTXOs',
      canDeny: true,
    });
  });

  it('sorts a UTXO with no value after the others', () => {
    const none = coin(5);
    const some = coin(9, ongoing);
    expect(denialSortValue(none, 'hops')).toBeGreaterThan(denialSortValue(some, 'hops') as number);
    expect(denialSortValue(none, 'next')).toBeGreaterThan(denialSortValue(some, 'next') as number);
    expect(denialSortValue(none, 'status') > denialSortValue(some, 'status')).toBe(true);
    expect(denialSortValue(some, 'id')).toBe(7);
    expect(denialSortValue(some, 'amount')).toBe(9);
  });

  it('merges the bitwindowd denials into the drivechaind UTXOs', () => {
    const txid = 'b'.repeat(64);
    const info = create(DenialInfoSchema, ongoing);
    const denials = denialsByOutput([
      create(BitwindowdUtxoSchema, { output: `${txid.toUpperCase()}:2`, denialInfo: info }),
      create(BitwindowdUtxoSchema, { output: `${txid}:3` }),
    ]);
    expect([...denials.keys()]).toEqual([`${txid}:2`]);
    const merged = denialCoin(create(UnspentOutputSchema, { txid, vout: 2, amountSats: 5_000n }), denials);
    expect(merged).toMatchObject({ output: `${txid}:2`, txid, vout: 2, valueSats: 5_000, denial: info });
  });
});

describe('denial dialog input', () => {
  const base = { hops: 3, delaySeconds: 900, batch: null, valueSats: 1_000_000, sizes: [], symbol: 'ECX' };

  it('reads the fields as Flutter does', () => {
    expect(hopsOf('')).toBe(3);
    expect(hopsOf('x')).toBe(3);
    expect(hopsOf(' 5 ')).toBe(5);
    expect(hopsOf('-1')).toBe(-1);
    expect(delaySeconds({ hops: '3', minutes: '15', hours: '1', days: 'x' })).toBe(15 * 60 + 3600);
    expect(targetSizes(['0.001', '', 'bad', '0.002'], 3)).toEqual([100_000]);
    expect(targetSizes(['0.001', '0.002'], 0)).toEqual([]);
  });

  it('gives the first reason that blocks the denial', () => {
    expect(denialInputError(base)).toBeNull();
    expect(denialInputError({ ...base, hops: 0 })).toBe('Enter 1 hop or more.');
    expect(denialInputError({ ...base, delaySeconds: 0 })).toBe('Enter a delay of 1 minute or more.');
    expect(denialInputError({ ...base, valueSats: 500 })).toBe('This UTXO is too small to pay for a hop.');
    expect(denialInputError({ ...base, valueSats: 11_092 })).toBe('This UTXO can pay for 1 hop at most.');
    expect(denialInputError({ ...base, valueSats: 25_000 })).toBe('This UTXO can pay for 2 hops at most.');
    expect(denialInputError({ ...base, sizes: [100] })).toBe('Enter a target size of 0.0000,0546 ECX or more.');
    expect(denialInputError({ ...base, sizes: [990_000] })).toBe(
      'Target sizes sum exceeds available balance after fees',
    );
  });

  it('checks a batch on its smallest paying UTXO', () => {
    const batch = [coin(1_000), coin(40_000), coin(2_000_000)];
    expect(payingCoins(batch, 3)).toEqual([batch[1], batch[2]]);
    expect(denialInputError({ ...base, batch, valueSats: null })).toBeNull();
    expect(denialInputError({ ...base, batch, valueSats: null, sizes: [10_000] })).toBe(
      'Target sizes sum exceeds available balance after fees',
    );
    expect(denialInputError({ ...base, batch: [coin(1_000)], valueSats: null })).toBe('No UTXO can pay for 3 hops.');
  });

  it('spreads the target sizes over random hops', () => {
    expect(spreadTargetSizes([], 3)).toBeNull();
    const spread = spreadTargetSizes([5_000, 7_000], 4, () => 0);
    expect(spread).toHaveLength(4);
    expect(spread?.filter((s) => s !== 0n).sort()).toEqual([5_000n, 7_000n]);
    expect(spreadTargetSizes([5_000], 1)).toEqual([5_000n]);
  });
});

describe('Modern denial text', () => {
  it('names the state and tells which denials run', () => {
    const none = coin(1);
    const active = coin(1, ongoing);
    const paused = coin(1, { ...ongoing, pausedAt: later(0) });
    const done = coin(1, { numHops: 3, hopsCompleted: 3 });
    expect([none, active, paused, done].map(denialStateText)).toEqual(['No deniability', 'Active', 'Paused', 'Completed']);
    expect([none, active, paused, done].map(denialRuns)).toEqual([false, true, true, false]);
  });

  it('matches by output, state and exact denial ID', () => {
    const active = coin(1, ongoing);
    expect(denialMatches(active, 'aaaa')).toBe(true);
    expect(denialMatches(active, 'active')).toBe(true);
    expect(denialMatches(active, '7')).toBe(true);
    expect(denialMatches(active, '77')).toBe(false);
  });

  it('writes delays and defaults', () => {
    expect(delayText({ hops: '3', minutes: '0', hours: '0', days: '0' })).toBe('0 min');
    expect(delayText({ hops: '3', minutes: '5', hours: '3', days: '1' })).toBe('1 day 3 hr 5 min');
    expect(defaultsText(normalDefaults)).toBe('3 hops, up to 15 min');
    expect(defaultsText(paranoidDefaults)).toBe('6 hops, up to 2 days');
    expect(usesDefaults({ ...normalDefaults }, normalDefaults)).toBe(true);
    expect(usesDefaults({ ...normalDefaults, hops: '4' }, normalDefaults)).toBe(false);
  });
});
