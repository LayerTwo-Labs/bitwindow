import { Code, ConnectError } from '@connectrpc/connect';
import { describe, expect, it } from 'vitest';
import { chainPath, defaultDerivationPath, displayKey, hiddenKey, isPasswordRefusal, middleCut } from '@/lib/hd-wallet';

describe('hd-wallet lib', () => {
  it('takes coin type 0 on mainnet and eCash, else 1', () => {
    expect(defaultDerivationPath('mainnet')).toBe("m/84'/0'/0'/0");
    expect(defaultDerivationPath('ecash')).toBe("m/84'/0'/0'/0");
    expect(defaultDerivationPath('regtest')).toBe("m/84'/1'/0'/0");
    expect(defaultDerivationPath('signet')).toBe("m/84'/1'/0'/0");
  });

  it('cuts paths and long values', () => {
    expect(chainPath("m/84'/1'/0'/0/17")).toBe('…/0/17');
    expect(middleCut('bcrt1qabcdefghijklmnopqrstuvwxyz')).toBe('bcrt1qa…tuvwxyz');
    expect(middleCut('short')).toBe('short');
  });

  it('hides only secret values', () => {
    expect(displayKey('seed', true, true)).toBe(hiddenKey + hiddenKey);
    expect(displayKey('seed', true, false)).toBe('seed');
    expect(displayKey('xpub', false, true)).toBe('xpub');
    expect(displayKey('', true, true)).toBe('');
  });

  it('treats only a gate refusal as a password refusal', () => {
    expect(isPasswordRefusal(new ConnectError('wrong wallet password', Code.PermissionDenied))).toBe(true);
    expect(isPasswordRefusal(new ConnectError('invalid mnemonic', Code.InvalidArgument))).toBe(false);
    expect(isPasswordRefusal(new ConnectError('set a wallet password', Code.FailedPrecondition))).toBe(false);
  });
});
