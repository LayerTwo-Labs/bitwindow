import { describe, expect, it } from 'vitest';
import { signetKey, signetMiningText } from '@/lib/core-network';

describe('signetKey', () => {
  it('takes the hash of a P2WPKH challenge and keeps any other script', () => {
    expect(signetKey(`0014${'ab'.repeat(20)}`)).toBe('ab'.repeat(20));
    expect(signetKey('5121abcd51ae')).toBe('5121abcd51ae');
    expect(signetKey('')).toBe('');
  });
});

describe('signetMiningText', () => {
  it('names the last addnode and a short key, like the app', () => {
    expect(signetMiningText(['a:1', 'b:2'], `0014${'12'.repeat(20)}`)).toBe(
      'On Signet, you cannot mine. Mining is done by a server located at b:2, which signs blocks using key 12121212…1212.',
    );
  });

  it('names an unknown server when the conf sets no addnode', () => {
    expect(signetMiningText([], '51')).toBe(
      'On Signet, you cannot mine. Mining is done by a server located at an unknown server, which signs blocks using key 51.',
    );
  });
});
