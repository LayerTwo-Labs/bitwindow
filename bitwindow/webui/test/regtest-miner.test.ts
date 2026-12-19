import { Code, ConnectError } from '@connectrpc/connect';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { type CallOptions, chainHeight, coinbaseMaturity, RegtestMiner } from '@/lib/regtest-miner';

const withPassword: CallOptions = { headers: { 'X-Wallet-Password': 'cGFzcw==' } };

function miner(mine = vi.fn(async (_address: string, _blocks: number, _options: CallOptions) => {})) {
  const mined = vi.fn();
  let n = 0;
  const m = new RegtestMiner({ mine, address: async () => `bcrt1q${n++}`, mined });
  return { m, mine, mined };
}

beforeEach(() => {
  vi.useFakeTimers();
});

afterEach(() => {
  vi.useRealTimers();
});

describe('RegtestMiner', () => {
  it('mines one block to the receive address with the password', async () => {
    const { m, mine, mined } = miner();
    const seen: boolean[] = [];
    m.subscribe(() => seen.push(m.snapshot().mining));
    await m.mineOne(withPassword);
    expect(mine).toHaveBeenCalledWith('bcrt1q0', 1, withPassword);
    expect(mined).toHaveBeenCalledTimes(1);
    expect(m.snapshot().blocksFound).toBe(1);
    expect(seen.at(0)).toBe(true);
    expect(seen.at(-1)).toBe(false);
  });

  it('mines to coinbase maturity in chunks before the next block, like the app bootstrap', async () => {
    const mine = vi.fn(async (_address: string, _blocks: number, _options: CallOptions) => {});
    const mined = vi.fn();
    const m = new RegtestMiner({ mine, address: async () => 'bcrt1qme', mined, height: async () => 40 });
    await m.mineOne(withPassword);
    expect(mine.mock.calls.map(([, blocks]) => blocks)).toEqual([20, 20, 20, 1, 1]);
    expect(mine.mock.calls.every(([address, , options]) => address === 'bcrt1qme' && options === withPassword)).toBe(true);
    expect(m.snapshot()).toMatchObject({ mining: false, blocksFound: 62 });
    expect(mined).toHaveBeenCalledTimes(5);
  });

  it('mines one block at or above coinbase maturity', async () => {
    const mine = vi.fn(async (_address: string, _blocks: number, _options: CallOptions) => {});
    const m = new RegtestMiner({ mine, address: async () => 'a', height: async () => coinbaseMaturity });
    await m.mineOne(withPassword);
    expect(mine.mock.calls.map(([, blocks]) => blocks)).toEqual([1]);
  });

  it('stops the bootstrap at the first failed chunk', async () => {
    const mine = vi.fn(async (_address: string, blocks: number, _options: CallOptions) => {
      if (mine.mock.calls.length === 2) {
        throw new Error(`could not mine ${blocks}`);
      }
    });
    const m = new RegtestMiner({ mine, address: async () => 'a', height: async () => 0 });
    await expect(m.mineOne(withPassword)).rejects.toThrow('could not mine 20');
    expect(m.snapshot()).toMatchObject({ mining: false, blocksFound: 20 });
  });

  it('throws the error of a failed block and counts no block', async () => {
    const { m, mined } = miner(
      vi.fn(async () => {
        throw new ConnectError('wrong wallet password', Code.PermissionDenied);
      }),
    );
    await expect(m.mineOne(withPassword)).rejects.toThrow('wrong wallet password');
    expect(m.snapshot()).toMatchObject({ mining: false, blocksFound: 0 });
    expect(mined).not.toHaveBeenCalled();
  });

  it('mines a block on each tick until auto-mine stops', async () => {
    const { m, mine } = miner();
    m.setIntervalSeconds(3);
    m.startAutoMine(withPassword);
    await vi.advanceTimersByTimeAsync(9000);
    expect(mine).toHaveBeenCalledTimes(3);
    expect(mine.mock.calls.every(([, , options]) => options === withPassword)).toBe(true);

    m.stopAutoMine();
    await vi.advanceTimersByTimeAsync(9000);
    expect(mine).toHaveBeenCalledTimes(3);
    expect(m.snapshot()).toMatchObject({ autoMine: false, blocksFound: 3 });
  });

  it('restarts the timer with a new interval and keeps at least one second', async () => {
    const { m, mine } = miner();
    m.startAutoMine(withPassword);
    m.setIntervalSeconds(0.2);
    expect(m.snapshot().intervalSeconds).toBe(1);
    await vi.advanceTimersByTimeAsync(2000);
    expect(mine).toHaveBeenCalledTimes(2);
    m.dispose();
  });

  it('stops auto-mine when the password is wrong', async () => {
    const { m } = miner(
      vi.fn(async () => {
        throw new ConnectError('wrong wallet password', Code.PermissionDenied);
      }),
    );
    m.setIntervalSeconds(1);
    m.startAutoMine(withPassword);
    await vi.advanceTimersByTimeAsync(1000);
    expect(m.snapshot()).toMatchObject({
      autoMine: false,
      error: 'Could not mine a block: wrong wallet password',
    });
  });

  it('keeps auto-mine on after another failure', async () => {
    let fail = true;
    const { m } = miner(
      vi.fn(async () => {
        if (fail) {
          fail = false;
          throw new ConnectError('enforcer is not connected', Code.Unavailable);
        }
      }),
    );
    m.setIntervalSeconds(1);
    m.startAutoMine(withPassword);
    await vi.advanceTimersByTimeAsync(1000);
    expect(m.snapshot()).toMatchObject({ autoMine: true, error: 'Could not mine a block: enforcer is not connected' });
    await vi.advanceTimersByTimeAsync(1000);
    expect(m.snapshot().blocksFound).toBe(1);
    m.dispose();
  });

  it('forgets the password on dispose', async () => {
    const { m, mine } = miner();
    m.setIntervalSeconds(1);
    m.startAutoMine(withPassword);
    m.dispose();
    await vi.advanceTimersByTimeAsync(3000);
    expect(mine).not.toHaveBeenCalled();
  });
});

describe('chainHeight', () => {
  it('takes the tip of a good snapshot and no bootstrap from a failed or absent one', () => {
    expect(chainHeight({ blocks: 40, error: '' })).toBe(40);
    expect(chainHeight({ blocks: 0, error: '' })).toBe(0);
    expect(chainHeight({ blocks: 0, error: 'Bitcoin Core does not answer' })).toBe(coinbaseMaturity);
    expect(chainHeight(undefined)).toBe(coinbaseMaturity);
  });
});
