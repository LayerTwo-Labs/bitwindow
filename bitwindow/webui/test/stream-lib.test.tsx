import { cleanup, renderHook, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { useSharedStream } from '@/lib/stream';

afterEach(cleanup);

/** A stream that sends its frames, then waits until its signal aborts. */
function fakeStream(frames: number[], opened: AbortSignal[]) {
  return (signal: AbortSignal) => {
    opened.push(signal);
    return (async function* () {
      yield* frames;
      await new Promise((resolve) => signal.addEventListener('abort', resolve));
    })();
  };
}

describe('useSharedStream', () => {
  it('opens one stream for all users of a key and gives each the frames', async () => {
    const opened: AbortSignal[] = [];
    const open = fakeStream([1, 2], opened);
    const a: number[] = [];
    const b: number[] = [];
    const first = renderHook(() => useSharedStream('frames', open, (n: number) => a.push(n)));
    const second = renderHook(() => useSharedStream('frames', open, (n: number) => b.push(n)));
    await waitFor(() => expect(a).toEqual([1, 2]));
    expect(opened).toHaveLength(1);

    first.unmount();
    expect(opened[0].aborted).toBe(false);
    second.unmount();
    expect(opened[0].aborted).toBe(true);
  });

  it('opens the stream again after all users left and a new one comes', async () => {
    const opened: AbortSignal[] = [];
    const open = fakeStream([1], opened);
    const first = renderHook(() => useSharedStream('again', open, () => {}));
    await waitFor(() => expect(opened).toHaveLength(1));
    first.unmount();
    const got: number[] = [];
    renderHook(() => useSharedStream('again', open, (n: number) => got.push(n)));
    await waitFor(() => expect(got).toEqual([1]));
    expect(opened).toHaveLength(2);
  });
});
