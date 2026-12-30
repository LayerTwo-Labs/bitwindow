import { describe, expect, it, vi } from 'vitest';
import { buildL1Data } from '@/lib/wallet-core';

vi.mock('@/gen/wallet-core/wallet_core', () => ({
  default: vi.fn(),
  buildL1Data: () => {
    throw new WebAssembly.RuntimeError('unreachable');
  },
}));

describe('wallet-core panic', () => {
  it('reaches the caller as a plain error', () => {
    expect(() => buildL1Data(new Uint8Array(), [], new Uint8Array(), { sats: 1n }, 0)).toThrow(
      'The wallet could not build the transaction. Reload the page and try again.',
    );
  });
});
