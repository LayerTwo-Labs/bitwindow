import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  chainInMode,
  pageInMode,
  parseChains,
  parseMode,
  parseGatewayUrl,
  paymentInMode,
  routeInMode,
  sidechainsOf,
  slotInMode,
  truthcoinFeatureInMode,
  walletActionInMode,
} from '@/lib/mode';
import { createClient } from '@connectrpc/connect';
import { AuthService } from '@/gen/web/v1/auth_pb';
import { webTransport } from '@/lib/wallet/web-transport';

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
  it('keeps only the slots of the browser wallet in public mode, and every slot in node mode', () => {
    expect(slotInMode(9, 'public')).toBe(true);
    expect(slotInMode(2, 'public')).toBe(true);
    expect(slotInMode(4, 'public')).toBe(false);
    expect(slotInMode(77, 'public')).toBe(false);
    expect(slotInMode(2, 'node')).toBe(true);
  });
});

describe('paymentInMode', () => {
  it('builds fee bumps only in node mode, and news posts in both modes', () => {
    expect(paymentInMode('feeBump', 'node')).toBe(true);
    expect(paymentInMode('feeBump', 'public')).toBe(false);
    expect(paymentInMode('news', 'node')).toBe(true);
    expect(paymentInMode('news', 'public')).toBe(true);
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

describe('parseChains', () => {
  it('shows every chain when the setting is absent or empty', () => {
    for (const text of [undefined, '', ' ']) {
      expect([...parseChains('public', text)]).toEqual(['l1', 'thunder', 'truthcoin', 'coinshift', 'bitnames']);
      expect(parseChains('node', text).size).toBe(5);
    }
  });

  it('reads a subset and ignores spaces', () => {
    expect([...parseChains('public', 'l1, thunder')]).toEqual(['l1', 'thunder']);
  });

  it('refuses an unknown chain', () => {
    expect(() => parseChains('public', 'l1,zside')).toThrow('unknown chain "zside"');
    expect(() => parseChains('public', 'l1,')).toThrow('unknown chain ""');
  });

  it('refuses a list with no l1', () => {
    expect(() => parseChains('public', 'thunder')).toThrow('must hold l1');
  });

  it('refuses the setting in node mode', () => {
    expect(() => parseChains('node', 'l1,thunder')).toThrow('only to NEXT_PUBLIC_BITWINDOW_MODE=public');
  });
});

describe('chainInMode with a subset', () => {
  const chains = sidechainsOf(parseChains('public', 'l1,thunder'));

  it('keeps only the shown sidechains in public mode', () => {
    expect([...chains]).toEqual(['thunder']);
    expect(chainInMode('thunder', 'public', chains)).toBe(true);
    for (const name of ['truthcoin', 'coinshift', 'bitnames', 'l1', 'zside', '']) {
      expect(chainInMode(name, 'public', chains)).toBe(false);
    }
    expect(chainInMode('truthcoin', 'node', chains)).toBe(true);
  });

  it('sends the page of a hidden sidechain away and keeps the other pages', () => {
    expect(routeInMode('/chain', 'thunder', 'public', chains)).toBe(true);
    expect(routeInMode('/chain', 'truthcoin', 'public', chains)).toBe(false);
    expect(routeInMode('/chain', '', 'public', chains)).toBe(false);
    expect(routeInMode('/', '', 'public', chains)).toBe(true);
    expect(routeInMode('/send', 'truthcoin', 'public', chains)).toBe(true);
  });
});

describe('NEXT_PUBLIC_BITWINDOW_CHAINS', () => {
  afterEach(() => {
    vi.unstubAllEnvs();
    vi.resetModules();
  });

  it('sets the sidechains of a public build', async () => {
    vi.stubEnv('NEXT_PUBLIC_BITWINDOW_MODE', 'public');
    vi.stubEnv('NEXT_PUBLIC_GATEWAY_URL', 'https://api.example.com');
    vi.stubEnv('NEXT_PUBLIC_BITWINDOW_CHAINS', 'l1,thunder');
    vi.resetModules();
    const mode = await import('@/lib/mode');
    expect([...mode.publicChains]).toEqual(['thunder']);
    expect(mode.slotInMode(9)).toBe(true);
    expect(mode.slotInMode(2)).toBe(false);
    const { useBitNamesActivity } = await import('@/lib/bitnames-activity');
    expect(useBitNamesActivity()).toEqual([]);
  });
});

describe('parseGatewayUrl', () => {
  it('keeps a path prefix and drops the slash at the end', () => {
    expect(parseGatewayUrl('public', 'https://wallet.example/api')).toBe('https://wallet.example/api');
    expect(parseGatewayUrl('public', 'https://wallet.example/api/')).toBe('https://wallet.example/api');
    expect(parseGatewayUrl('public', 'https://api.example')).toBe('https://api.example');
    expect(parseGatewayUrl('public', 'http://localhost:3931')).toBe('http://localhost:3931');
    expect(parseGatewayUrl('node', undefined)).toBe('');
    expect(() => parseGatewayUrl('public', 'http://wallet.example/api')).toThrow('https');
    expect(() => parseGatewayUrl('public', '')).toThrow('NEXT_PUBLIC_GATEWAY_URL');
  });

  it('sends each call under the path prefix', async () => {
    const urls: string[] = [];
    vi.stubGlobal('fetch', async (input: RequestInfo | URL) => {
      urls.push(String(input));
      return new Response(new Uint8Array(), { status: 200, headers: { 'content-type': 'application/proto' } });
    });
    try {
      await createClient(AuthService, webTransport(parseGatewayUrl('public', 'https://wallet.example/api/'))).getSession({});
    } finally {
      vi.unstubAllGlobals();
    }
    expect(urls).toEqual(['https://wallet.example/api/web.v1.AuthService/GetSession']);
  });
});
