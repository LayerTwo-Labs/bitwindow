import { create } from '@bufbuild/protobuf';
import { Code, ConnectError } from '@connectrpc/connect';
import { describe, expect, it } from 'vitest';
import { type Run, RunSchema, RunStatus } from '@/gen/consolidation/v1/consolidation_pb';
import {
  GetTransactionDetailsResponseSchema,
  type TransactionEntry,
  TransactionEntrySchema,
  UnspentOutputSchema,
} from '@/gen/walletmanager/v1/walletmanager_pb';
import { planConsolidation } from '@/lib/consolidation';
import {
  type CallOptions,
  type ConsolidationDeps,
  ConsolidationRuns,
  dropLine,
  newestReplacement,
  walletTxs,
} from '@/lib/consolidation-runs';

const good = { headers: { 'X-Wallet-Password': btoa('pass') } };
const bad = { headers: { 'X-Wallet-Password': btoa('nope') } };

const coin = (id: string, sats: number) =>
  create(UnspentOutputSchema, {
    txid: id,
    vout: 0,
    amountSats: BigInt(sats),
    address: 'bcrt1q6njrk7dd474vdmp3lrewjy9e52tny879g56kyx',
    inputWeightUnits: 272,
    safe: true,
  });

const plan = (count: number) =>
  planConsolidation({
    coins: Array.from({ length: count }, (_, i) => coin(`c${i}`, 50_000)),
    feeRateSatPerVbyte: 1,
    destinationKind: 'p2wpkh',
  });

function fake(stored: Run[] = []) {
  const db = new Map(stored.map((r) => [r.id, r]));
  const log: string[] = [];
  let next = stored.length;
  const state = {
    sendError: null as Error | null,
    payTo: null as string | null,
    saveCalls: 0,
    onSend: () => {},
    onSave: () => {},
  };
  const check = (options: CallOptions) => {
    if (options.headers?.['X-Wallet-Password'] !== btoa('pass')) {
      throw new ConnectError('wrong wallet password', Code.PermissionDenied);
    }
  };
  const deps: ConsolidationDeps = {
    listRuns: async () => [...db.values()],
    replaceRuns: async (_walletId, runs, options) => {
      check(options);
      if ([...db.values()].some((r) => r.coinsFrozen)) {
        throw new ConnectError('a consolidation run still holds frozen coins', Code.FailedPrecondition);
      }
      db.clear();
      const ids = runs.map((r) => {
        const id = `r${next++}`;
        db.set(id, create(RunSchema, { ...r, id }));
        return id;
      });
      log.push(`replace ${runs.length} frozen=${runs.map((r) => r.coinsFrozen).join(',')}`);
      return ids;
    },
    saveRun: async (run, options) => {
      state.saveCalls++;
      check(options);
      db.set(run.id, run);
      state.onSave();
      log.push(`save ${run.id} ${RunStatus[run.status]} frozen=${run.coinsFrozen}`);
    },
    newAddress: async () => {
      log.push('address');
      return 'bcrt1qdest';
    },
    send: async (input, options) => {
      check(options);
      log.push(`send ${input.inputs.length} ${input.amountSats} to ${input.address}`);
      state.onSend();
      if (state.sendError) {
        throw state.sendError;
      }
      return 't'.repeat(64);
    },
    details: async () =>
      create(GetTransactionDetailsResponseSchema, {
        vsizeVbytes: 200,
        outputs: [{ address: state.payTo ?? 'bcrt1qdest', valueSats: 99_000n, isMine: state.payTo === null }],
      }),
    sendAgain: async (_walletId, txid, options) => {
      check(options);
      log.push(`sendAgain ${txid}`);
    },
    coinsChanged: async () => {},
    historyChanged: async () => {},
    errorText: (err) => (err instanceof ConnectError ? err.rawMessage : String(err)),
  };
  const runs = new ConsolidationRuns(deps);
  return { runs, db, log, state };
}

async function ready(runs: ConsolidationRuns) {
  runs.setContext('regtest', 'w1');
  await runs.load();
  await Promise.resolve();
}

const entry = (txid: string, extra: Partial<Omit<TransactionEntry, '$typeName'>> = {}) =>
  create(TransactionEntrySchema, { txid, address: 'bcrt1qdest', confirmations: 0, ...extra });

const stored = (status: RunStatus, extra: Partial<Omit<Run, '$typeName'>> = {}) =>
  create(RunSchema, { id: 'r0', outpoints: ['c0:0', 'c1:0'], status, vbytes: 150n, outputSats: 99_000n, ...extra });

describe('run helpers', () => {
  it('drops error lines, follows replacements and reads the history', () => {
    expect(dropLine('a\nb: 1\nc', 'b:')).toBe('a\nc');
    expect(dropLine('b: 1', 'b:')).toBeNull();
    expect(
      newestReplacement(
        'a',
        new Map([
          ['a', 'b'],
          ['b', 'c'],
        ]),
      ),
    ).toBe('c');
    expect(
      newestReplacement(
        'a',
        new Map([
          ['a', 'b'],
          ['b', 'a'],
        ]),
      ),
    ).toBe('a');
    const txs = walletTxs([
      entry('x', { blockHeight: 5, confirmations: 1 }),
      entry('x', { address: 'other' }),
      entry('gone', { confirmations: -1 }),
      entry('old', { replacedByTxid: true }),
    ]);
    expect(txs).toEqual([
      {
        txid: 'x',
        confirmed: true,
        notInMempool: false,
        abandoned: false,
        addresses: new Set(['bcrt1qdest', 'other']),
      },
    ]);
  });
});

describe('ConsolidationRuns', () => {
  it('freezes, sends and freezes the coins again', async () => {
    const { runs, db, log } = fake();
    await ready(runs);
    expect(runs.startBlockReason).toBeNull();
    await runs.start('w1', plan(3), good);

    expect(log).toEqual([
      'replace 1 frozen=true',
      'address',
      'save r0 SENDING frozen=false',
      'send 3 150000 to bcrt1qdest',
      'save r0 PENDING frozen=true',
      'save r0 PENDING frozen=true',
    ]);
    const [run] = runs.runs;
    expect(run.status).toBe(RunStatus.PENDING);
    expect(run.txid).toBe('t'.repeat(64));
    expect(run.vbytes).toBe(200);
    expect(run.outputSats).toBe(99_000);
    expect(runs.running).toBe(false);
    expect(db.get('r0')?.coinsFrozen).toBe(true);
    expect(runs.startBlockReason).toBe(
      'The last consolidation still waits. Let it confirm, or unfreeze its coins, before you start another.',
    );
  });

  it('fails every run on a wrong password and sends nothing', async () => {
    const { runs, log } = fake();
    await ready(runs);
    await runs.start('w1', plan(3), bad);
    expect(log).toEqual([]);
    expect(runs.runs.map((r) => [r.status, r.error, r.coinsFrozen])).toEqual([
      [RunStatus.FAILED, 'wrong wallet password', false],
    ]);
    expect(runs.startBlockReason).toBeNull();
  });

  it('keeps the coins frozen when the send fails', async () => {
    const { runs, state } = fake();
    await ready(runs);
    state.sendError = new ConnectError('insufficient fee', Code.Internal);
    await runs.start('w1', plan(2), good);
    const [run] = runs.runs;
    expect(run.status).toBe(RunStatus.FAILED);
    expect(run.coinsFrozen).toBe(true);
    expect(run.error).toBe(
      'insufficient fee\nThe coins stay frozen, because the node may still hold the transaction. Unfreeze them once you know it does not.',
    );
    expect(run.canUnfreeze).toBe(true);

    expect(await runs.unfreeze(run, bad)).toBe('BitWindow could not unfreeze the coins: wrong wallet password');
    expect(run.coinsFrozen).toBe(true);
    expect(await runs.unfreeze(run, good)).toBeNull();
    expect(run.coinsFrozen).toBe(false);
    expect(run.error).toBe('insufficient fee');
    expect(runs.canClear).toBe(true);

    expect(await runs.clear(bad)).toBe('BitWindow could not clear the runs: wrong wallet password');
    expect(runs.runs).toHaveLength(1);
    expect(await runs.clear(good)).toBeNull();
    expect(runs.runs).toEqual([]);
  });

  it('saves a confirmed run before a clear', async () => {
    const { runs, db } = fake([stored(RunStatus.PENDING, { txid: 'a'.repeat(64), coinsFrozen: true })]);
    await ready(runs);
    runs.setHistory([entry('a'.repeat(64), { blockHeight: 10, confirmations: 1 })]);
    expect(runs.canClear).toBe(true);
    expect(await runs.clear(bad)).toBe('BitWindow could not save this run: wrong wallet password');
    expect(runs.runs).toHaveLength(1);
    expect(await runs.clear(good)).toBeNull();
    expect(runs.runs).toEqual([]);
    expect(db.size).toBe(0);
  });

  it('keeps a run unsaved when it confirms during its save', async () => {
    const { runs, db, state } = fake();
    await ready(runs);
    let saves = 0;
    state.onSave = () => {
      if (++saves === 3) {
        runs.setHistory([entry('t'.repeat(64), { blockHeight: 10, confirmations: 1 })]);
      }
    };
    await runs.start('w1', plan(2), good);
    const [run] = runs.runs;
    expect(run.status).toBe(RunStatus.CONFIRMED);
    expect(run.unsaved).toBe(true);
    expect(db.get('r0')?.status).toBe(RunStatus.PENDING);
    expect(await runs.clear(good)).toBeNull();
    expect(db.size).toBe(0);
  });

  it('marks a confirmed run and saves it before the next start', async () => {
    const { runs, db, log } = fake([stored(RunStatus.PENDING, { txid: 'a'.repeat(64), coinsFrozen: true })]);
    await ready(runs);
    runs.setHistory([entry('a'.repeat(64), { blockHeight: 10, confirmations: 1 })]);
    const [run] = runs.runs;
    expect(run.status).toBe(RunStatus.CONFIRMED);
    expect(run.unsaved).toBe(true);
    expect(db.get('r0')?.status).toBe(RunStatus.PENDING);
    expect(runs.startBlockReason).toBeNull();

    await expect(runs.start('w1', plan(2), bad)).rejects.toThrow(
      'BitWindow could not save this run: wrong wallet password',
    );
    expect(db.get('r0')?.status).toBe(RunStatus.PENDING);
    await runs.start('w1', plan(2), good);
    expect(log[0]).toBe('save r0 CONFIRMED frozen=false');
    expect(runs.runs[0].status).toBe(RunStatus.PENDING);
  });

  it('stops the saves at the first wrong password', async () => {
    const confirmed = (id: string, t: string) => stored(RunStatus.PENDING, { id, txid: t.repeat(64), coinsFrozen: true });
    const { runs, state } = fake([confirmed('r0', 'a'), confirmed('r1', 'b'), confirmed('r2', 'c')]);
    await ready(runs);
    runs.setHistory(['a', 'b', 'c'].map((t) => entry(t.repeat(64), { blockHeight: 10, confirmations: 1 })));
    await expect(runs.start('w1', plan(2), bad)).rejects.toThrow('wrong wallet password');
    expect(state.saveCalls).toBe(1);
  });

  it('starts nothing when the wallet changes during the saves', async () => {
    const { runs, log, state } = fake([stored(RunStatus.PENDING, { txid: 'a'.repeat(64), coinsFrozen: true })]);
    await ready(runs);
    runs.setHistory([entry('a'.repeat(64), { blockHeight: 10, confirmations: 1 })]);
    state.onSave = () => runs.setContext('regtest', 'w2');
    await expect(runs.start('w1', plan(2), good)).rejects.toThrow('The wallet changed.');
    expect(log.filter((l) => l.startsWith('replace') || l.startsWith('send'))).toEqual([]);
  });

  it('settles the runs a closed tab left behind', async () => {
    const { runs } = fake([
      stored(RunStatus.SENDING, { coinsFrozen: true }),
      stored(RunStatus.QUEUED, { id: 'r1', coinsFrozen: true }),
    ]);
    await ready(runs);
    expect(runs.runs.map((r) => [RunStatus[r.status], r.unsaved, r.coinsFrozen])).toEqual([
      ['FAILED', true, true],
      ['STOPPED', true, true],
    ]);
    expect(runs.runs[0].error).toMatch(/^BitWindow closed during this send\./);
    expect(runs.reservedOutpoints.size).toBe(0);
  });

  it('gives the coins back when another transaction spent them', async () => {
    const { runs, db, state } = fake([stored(RunStatus.PENDING, { txid: 'a'.repeat(64), coinsFrozen: true })]);
    await ready(runs);
    state.payTo = 'bcrt1qsomeoneelse';
    runs.setHistory([entry('b'.repeat(64), { replacedTxids: ['a'.repeat(64)] })]);
    await new Promise((r) => setTimeout(r, 0));
    const [run] = runs.runs;
    expect(run.txid).toBe('b'.repeat(64));
    expect(run.status).toBe(RunStatus.FAILED);
    expect(run.releaseOnSave).toBe(true);

    await runs.start('w1', plan(2), good);
    expect(db.has('r0')).toBe(false);
    expect(runs.runs).toHaveLength(1);
  });

  it('sends a dropped transaction again', async () => {
    const txid = 'a'.repeat(64);
    const { runs, log } = fake([stored(RunStatus.PENDING, { txid, coinsFrozen: true })]);
    await ready(runs);
    runs.setHistory([entry(txid, { notInMempool: true })]);
    const [run] = runs.runs;
    expect(runs.isDropped(run)).toBe(true);
    expect(await runs.sendAgain(run, bad)).toBe(
      'BitWindow could not send the transaction again: wrong wallet password',
    );
    expect(run.error).toBe('BitWindow could not send the transaction again: wrong wallet password');
    expect(await runs.sendAgain(run, good)).toBeNull();
    expect(run.error).toBeNull();
    expect(log).toEqual([`sendAgain ${txid}`]);
  });

  it('stops after the transaction that runs now', async () => {
    const { runs, log, state } = fake();
    await ready(runs);
    let reserved = 0;
    state.onSend = () => {
      reserved = runs.reservedOutpoints.size;
      runs.requestStop();
    };
    const big = planConsolidation({
      coins: Array.from({ length: 2000 }, (_, i) => coin(`c${i}`, 50_000)),
      feeRateSatPerVbyte: 1,
      destinationKind: 'p2wpkh',
    });
    expect(big.transactionCount).toBeGreaterThan(1);
    await runs.start('w1', big, good);
    const [first, ...rest] = runs.runs;
    expect(first.status).toBe(RunStatus.PENDING);
    expect(first.coinsFrozen).toBe(true);
    expect(rest.every((r) => r.status === RunStatus.STOPPED && !r.coinsFrozen)).toBe(true);
    expect(log.filter((l) => l.startsWith('send'))).toHaveLength(1);
    expect(reserved).toBe(rest.reduce((sum, r) => sum + r.coinCount, 0));
    expect(runs.reservedOutpoints.size).toBe(0);
  });
});
