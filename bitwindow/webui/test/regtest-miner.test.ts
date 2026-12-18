import { Code, ConnectError } from '@connectrpc/connect';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { type CallOptions, RegtestMiner } from '@/lib/regtest-miner';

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
    expect(seen).toEqual([true, false]);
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
