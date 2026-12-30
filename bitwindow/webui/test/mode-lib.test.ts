import { describe, expect, it } from 'vitest';
import { pageInMode, parseMode, paymentInMode, slotInMode, truthcoinFeatureInMode, walletActionInMode } from '@/lib/mode';

describe('pageInMode', () => {
  it('keeps every page in node mode', () => {
    expect(pageInMode('/message-signer', 'node')).toBe(true);
    expect(pageInMode('/send', 'node')).toBe(true);
  });

  it('keeps the browser wallet pages and leaves out the node-only pages in public mode', () => {
    for (const path of ['/wallet', '/wallet/generate', '/wallet/paste-seed', '/send', '/receive', '/explorer']) {
      expect(pageInMode(path, 'public')).toBe(true);
    }
    expect(pageInMode('/message-signer', 'public')).toBe(false);
  });
});

describe('walletActionInMode', () => {
  it('allows every wallet action in node mode and only new seeds in public mode', () => {
    for (const action of ['create', 'generate', 'pasteSeed', 'importDescriptor', 'encryption', 'edit', 'backup'] as const) {
      expect(walletActionInMode(action, 'node')).toBe(true);
    }
    expect(walletActionInMode('generate', 'public')).toBe(true);
    expect(walletActionInMode('pasteSeed', 'public')).toBe(true);
    for (const action of ['create', 'importDescriptor', 'encryption', 'edit', 'backup'] as const) {
      expect(walletActionInMode(action, 'public')).toBe(false);
    }
  });
});

describe('parseMode', () => {
  it('refuses an unknown mode', () => {
    expect(() => parseMode('server')).toThrow();
  });
});

describe('slotInMode', () => {
  it('keeps only the Thunder slot in public mode, and every slot in node mode', () => {
    expect(slotInMode(9, 'public')).toBe(true);
    expect(slotInMode(2, 'public')).toBe(false);
    expect(slotInMode(77, 'public')).toBe(false);
    expect(slotInMode(2, 'node')).toBe(true);
  });
});

describe('paymentInMode', () => {
  it('builds fee bumps and news posts only in node mode', () => {
    for (const payment of ['feeBump', 'news'] as const) {
      expect(paymentInMode(payment, 'node')).toBe(true);
      expect(paymentInMode(payment, 'public')).toBe(false);
    }
  });
});

describe('truthcoinFeatureInMode', () => {
  it('shows Channels, the Vote Simulator and Import key only in node mode', () => {
    for (const feature of ['channels', 'simulator', 'importKey'] as const) {
      expect(truthcoinFeatureInMode(feature, 'node')).toBe(true);
      expect(truthcoinFeatureInMode(feature, 'public')).toBe(false);
    }
  });
});
