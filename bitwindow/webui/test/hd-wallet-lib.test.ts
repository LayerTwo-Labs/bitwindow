import { describe, expect, it } from 'vitest';
import { defaultDerivationPath } from '@/lib/hd-wallet';

describe('hd-wallet lib', () => {
  it('takes coin type 0 on mainnet and eCash, else 1', () => {
    expect(defaultDerivationPath('mainnet')).toBe("m/84'/0'/0'/0");
    expect(defaultDerivationPath('ecash')).toBe("m/84'/0'/0'/0");
    expect(defaultDerivationPath('regtest')).toBe("m/84'/1'/0'/0");
    expect(defaultDerivationPath('signet')).toBe("m/84'/1'/0'/0");
  });
});
