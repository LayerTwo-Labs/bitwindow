import { Code, ConnectError } from '@connectrpc/connect';
import { describe, expect, it } from 'vitest';
import { retryRead } from '@/lib/rpc';

describe('retryRead', () => {
  it('tries a failed read one more time', () => {
    expect(retryRead(0, new ConnectError('down', Code.Unavailable))).toBe(true);
    expect(retryRead(0, new Error('network'))).toBe(true);
    expect(retryRead(1, new ConnectError('down', Code.Unavailable))).toBe(false);
  });

  it('does not try again when the answer cannot change', () => {
    expect(retryRead(0, new ConnectError('public mode has no X', Code.Unimplemented))).toBe(false);
    expect(retryRead(0, new ConnectError('no', Code.PermissionDenied))).toBe(false);
  });
});
