import { create, type MessageInitShape } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { ChequeSchema, PreviewSweepResponseSchema } from '@/gen/wallet/v1/wallet_pb';
import {
  checkAmount,
  checkDay,
  checkMissingSats,
  checkStatus,
  explorerAddressUrl,
  explorerBlockUrl,
  explorerTxUrl,
  formatCheckDate,
  fundProblem,
  holdsCoins,
  needsFunds,
  serialQueue,
  sweepProblem,
} from '@/lib/checks';
import { formatDay } from '@/lib/format';

const cheque = (fields: MessageInitShape<typeof ChequeSchema> = {}) =>
  create(ChequeSchema, { id: 1n, address: 'bcrt1qcheck', expectedAmountSats: 100_000n, ...fields });

describe('checkAmount', () => {
  it('gives the Flutter errors', () => {
    expect(checkAmount('  ')).toEqual({ error: 'Please enter an amount' });
    expect(checkAmount('abc')).toEqual({ error: 'Please enter a valid amount' });
    expect(checkAmount('0')).toEqual({ error: 'Please enter a valid amount' });
    expect(checkAmount('0.00000545')).toEqual({ error: 'Please enter a valid amount' });
    expect(checkAmount('21000001')).toEqual({ error: 'Please enter a valid amount' });
  });

  it('reads coin text as sats', () => {
    expect(checkAmount('0.00000546')).toEqual({ sats: 546n });
    expect(checkAmount('0.001')).toEqual({ sats: 100_000n });
  });
});

describe('check status', () => {
  it('labels each state', () => {
    const awaiting = cheque();
    const partly = cheque({ fundedTxids: ['a'], actualAmountSats: 40_000n, onCheckSats: 40_000n });
    const funded = cheque({ fundedTxids: ['a'], funded: true, actualAmountSats: 100_000n, onCheckSats: 100_000n });
    const swept = cheque({ fundedTxids: ['a'], funded: true, sweptTxid: 'b' });
    expect([awaiting, partly, funded, swept].map(checkStatus)).toEqual(['Unfunded', 'Partly funded', 'Funded', 'Swept']);
    expect([awaiting, partly, funded, swept].map(needsFunds)).toEqual([true, true, false, false]);
    expect(checkMissingSats(partly)).toBe(60_000n);
    expect(checkMissingSats(funded)).toBe(0n);
  });

  it('holds coins only while the check is not swept', () => {
    expect(holdsCoins(cheque({ onCheckSats: 5n }))).toBe(true);
    expect(holdsCoins(cheque({ onCheckSats: 0n }))).toBe(false);
    expect(holdsCoins(cheque({ onCheckSats: 5n, sweptTxid: 'b' }))).toBe(false);
  });
});

describe('checkDay', () => {
  it('gives the day of the check, or null for an unset time', () => {
    expect(checkDay(cheque())).toBeNull();
    expect(checkDay(cheque({ createdAt: { seconds: BigInt(new Date(2026, 11, 12, 12).getTime() / 1000) } }))).toBe(formatDay(new Date(2026, 11, 12, 12)));
  });
});

describe('formatCheckDate', () => {
  it('gives a dash for an unset time', () => {
    expect(formatCheckDate(undefined)).toBe('-');
    expect(formatCheckDate({ seconds: 0n, nanos: 0 } as never)).toBe('-');
  });
});

describe('sweepProblem', () => {
  it('refuses an empty key and gives the server reason as a sentence', () => {
    expect(sweepProblem(create(PreviewSweepResponseSchema, {}))).toBe('This key holds no coins.');
    expect(sweepProblem(create(PreviewSweepResponseSchema, { amountSats: 300n, invalidReason: 'fee eats it' }))).toBe(
      'Fee eats it.',
    );
    expect(sweepProblem(create(PreviewSweepResponseSchema, { amountSats: 300n }))).toBeNull();
  });
});

describe('fundProblem', () => {
  it('refuses a payment below the minimum', () => {
    expect(fundProblem(0n)).toBe('the check is already funded');
    expect(fundProblem(100n)).toBe('the check needs 100 sats, less than the 546 sat minimum of a payment');
    expect(fundProblem(546n)).toBeNull();
  });
});

describe('explorerAddressUrl', () => {
  it('picks the explorer of the network', () => {
    expect(explorerAddressUrl('a', 'mainnet', '')).toBe('https://mempool.space/address/a');
    expect(explorerAddressUrl('a', 'ecash', 'explorer.ecash.example')).toBe('https://explorer.ecash.example/address/a');
    expect(explorerAddressUrl('a', 'testnet', '')).toBe('https://explorer.testnet.drivechain.info/address/a');
    expect(explorerAddressUrl('a', 'regtest', '')).toBe('https://explorer.signet.drivechain.info/address/a');
  });

  it('uses the host of the network list first', () => {
    expect(explorerTxUrl('t', 'mainnet', 'mempool.example')).toBe('https://mempool.example/tx/t');
    expect(explorerBlockUrl('h', 'signet', 'explorer.example')).toBe('https://explorer.example/block/h');
    expect(explorerBlockUrl('h', 'regtest', '')).toBe('https://explorer.signet.drivechain.info/block/h');
  });
});

describe('serialQueue', () => {
  it('runs one task at a time and goes on after a failure', async () => {
    const run = serialQueue();
    let active = 0;
    let most = 0;
    const task = (fail: boolean) => async () => {
      active += 1;
      most = Math.max(most, active);
      await new Promise((resolve) => setTimeout(resolve, 5));
      active -= 1;
      if (fail) {
        throw new Error('no');
      }
      return 'ok';
    };
    const results = await Promise.allSettled([run(task(false)), run(task(true)), run(task(false))]);
    expect(most).toBe(1);
    expect(results.map((r) => r.status)).toEqual(['fulfilled', 'rejected', 'fulfilled']);
  });
});
