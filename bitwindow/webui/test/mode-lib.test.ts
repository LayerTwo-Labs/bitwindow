import { describe, expect, it } from 'vitest';
import { pageInMode, parseMode } from '@/lib/mode';

describe('pageInMode', () => {
  it('keeps every page in node mode', () => {
    expect(pageInMode('/message-signer', 'node')).toBe(true);
    expect(pageInMode('/send', 'node')).toBe(true);
  });

  it('leaves out the pages that sign with the node wallet in public mode', () => {
    for (const path of ['/wallet', '/send', '/receive', '/message-signer']) {
      expect(pageInMode(path, 'public')).toBe(false);
    }
    expect(pageInMode('/explorer', 'public')).toBe(true);
  });
});

describe('parseMode', () => {
  it('refuses an unknown mode', () => {
    expect(() => parseMode('server')).toThrow();
  });
});
