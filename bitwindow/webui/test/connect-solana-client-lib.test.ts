// @vitest-environment node

import { afterEach, describe, expect, it, vi } from 'vitest';
import { registerBitWindowSolana, solanaChain } from '../connect-client/bitwindow-connect.js';

const channel = 'bitwindow-connect/1';
const walletOrigin = 'https://wallet.example';
const address = 'HAgk14JpMQLgt6rVgv7cBQFJWFto5Dqxi472uT3DKpqk';

type Sent = { message: { type: string; id?: string; method?: string; params?: Record<string, string> }; target: string };

function fakeSite() {
  const target = new EventTarget();
  const popup = {
    closed: false,
    sent: [] as Sent[],
    postMessage(message: Sent['message'], to: string) {
      this.sent.push({ message, target: to });
    },
    close() {
      this.closed = true;
    },
  };
  const opened: string[] = [];
  const win = {
    open: (url: string) => {
      opened.push(url);
      return popup;
    },
    addEventListener: target.addEventListener.bind(target),
    removeEventListener: target.removeEventListener.bind(target),
    dispatchEvent: target.dispatchEvent.bind(target),
    setInterval: (fn: () => void, ms: number) => setInterval(fn, ms),
    clearInterval: (id: ReturnType<typeof setInterval>) => clearInterval(id),
  };
  const fromWallet = (data: unknown) => target.dispatchEvent(Object.assign(new Event('message'), { data, origin: walletOrigin, source: popup }));
  /** Answers the next request of method with result. */
  const answer = async (method: string, result: unknown) => {
    await vi.waitFor(() => expect(popup.sent.at(-1)?.message.method).toBe(method));
    const last = popup.sent.at(-1) as Sent;
    fromWallet({ channel, type: 'response', id: last.message.id, result });
    return last.message.params;
  };
  return { win: win as unknown as Window, target, popup, opened, fromWallet, answer };
}

async function connected(site: ReturnType<typeof fakeSite>, wallet: ReturnType<typeof registerBitWindowSolana>) {
  const features = wallet.features as Record<string, { connect?: () => Promise<{ accounts: unknown[] }> }>;
  const connecting = features['standard:connect'].connect?.();
  site.fromWallet({ channel, type: 'ready' });
  await site.answer('connect', { network: 'ecash', chains: ['solana'], identityKey: 'k' });
  await site.answer('getSolanaAccount', { address });
  return connecting;
}

afterEach(() => {
  vi.unstubAllGlobals();
  vi.resetModules();
});

describe('BitWindow Solana wallet', () => {
  it('registers with a Wallet Standard app that loads after it, and one that loads before it', async () => {
    const site = fakeSite();
    vi.stubGlobal('window', site.win);
    const wallet = registerBitWindowSolana({ walletOrigin, window: site.win });
    const { getWallets } = await import('@wallet-standard/app');
    expect(getWallets().get()).toEqual([wallet]);

    const later = registerBitWindowSolana({ walletOrigin, window: site.win });
    expect(getWallets().get()).toEqual([wallet, later]);
  });

  it('names the eCash Solana chain, with the connect, events and Solana sign features', () => {
    const site = fakeSite();
    const wallet = registerBitWindowSolana({ walletOrigin, window: site.win });
    expect(wallet).toMatchObject({ version: '1.0.0', name: 'BitWindow', chains: [solanaChain], accounts: [] });
    expect(wallet.icon).toMatch(/^data:image\/png;base64,[A-Za-z0-9+/]+=*$/);
    expect(solanaChain).toBe('solana:ecash');
    const features = wallet.features as Record<string, { version: string; supportedTransactionVersions?: unknown }>;
    expect(Object.keys(features).sort()).toEqual([
      'solana:signAndSendTransaction',
      'solana:signMessage',
      'solana:signTransaction',
      'standard:connect',
      'standard:events',
    ]);
    for (const feature of Object.values(features)) {
      expect(feature.version).toBe('1.0.0');
    }
    expect(features['solana:signTransaction'].supportedTransactionVersions).toEqual(['legacy', 0]);
    expect(features['solana:signAndSendTransaction'].supportedTransactionVersions).toEqual(['legacy', 0]);
  });

  it('connects through the popup with a Solana grant, and gives the account with its key', async () => {
    const site = fakeSite();
    const wallet = registerBitWindowSolana({ walletOrigin, window: site.win });
    const changes: unknown[] = [];
    (wallet.features['standard:events'] as { on: (e: string, l: (p: unknown) => void) => void }).on('change', (p) => changes.push(p));

    const { accounts } = (await connected(site, wallet)) as { accounts: { address: string; publicKey: Uint8Array }[] };
    expect(site.opened).toEqual([`${walletOrigin}/connect`]);
    expect(accounts).toEqual(wallet.accounts);
    expect(accounts[0]).toMatchObject({ address, chains: [solanaChain] });
    expect(accounts[0].publicKey).toHaveLength(32);
    expect(changes).toEqual([{ accounts }]);

    site.fromWallet({ channel, type: 'event', name: 'grantChanged', data: null });
    expect(wallet.accounts).toEqual([]);
  });

  it('sends transactions and messages as base64, and reads the signed answers', async () => {
    const site = fakeSite();
    const wallet = registerBitWindowSolana({ walletOrigin, window: site.win });
    await connected(site, wallet);
    const [account] = wallet.accounts;
    type Call = (input: Record<string, unknown>) => Promise<Record<string, Uint8Array>[]>;
    const call = (feature: string, method: string) => (wallet.features[feature] as Record<string, Call>)[method];

    const signing = call('solana:signTransaction', 'signTransaction')({ account, transaction: Uint8Array.of(1, 2, 3) });
    expect(await site.answer('signSolanaTransaction', { transaction: 'BAUG' })).toEqual({ transaction: 'AQID' });
    expect(await signing).toEqual([{ signedTransaction: Uint8Array.of(4, 5, 6) }]);

    const sending = call('solana:signAndSendTransaction', 'signAndSendTransaction')({ account, chain: solanaChain, transaction: Uint8Array.of(7) });
    expect(await site.answer('signAndSendSolanaTransaction', { signature: '1112' })).toEqual({ transaction: 'Bw==' });
    expect(await sending).toEqual([{ signature: Uint8Array.of(0, 0, 0, 1) }]);

    const message = new TextEncoder().encode('hi');
    const proving = call('solana:signMessage', 'signMessage')({ account, message });
    expect(await site.answer('signSolanaMessage', { signature: 'CQ==' })).toEqual({ message: 'aGk=' });
    expect(await proving).toEqual([{ signedMessage: message, signature: Uint8Array.of(9) }]);
  });

  it('opens a new popup on the first call after the popup closed, and refuses an account of another wallet', async () => {
    vi.useFakeTimers({ toFake: ['setInterval', 'clearInterval'] });
    try {
      const site = fakeSite();
      const wallet = registerBitWindowSolana({ walletOrigin, window: site.win });
      await connected(site, wallet);
      const [account] = wallet.accounts;
      site.popup.closed = true;
      vi.advanceTimersByTime(600);
      site.popup.closed = false;

      type Call = (input: Record<string, unknown>) => Promise<unknown>;
      const signMessage = (wallet.features['solana:signMessage'] as Record<string, Call>).signMessage;
      const proving = signMessage({ account, message: Uint8Array.of(104, 105) });
      await vi.waitFor(() => expect(site.opened).toHaveLength(2));
      site.fromWallet({ channel, type: 'ready' });
      await site.answer('connect', { network: 'ecash', chains: ['solana'], identityKey: 'k' });
      await site.answer('getSolanaAccount', { address: '11111111111111111111111111111112' });
      await expect(proving).rejects.toMatchObject({ code: 4100 });
      expect(wallet.accounts[0].address).toBe('11111111111111111111111111111112');
      expect(site.popup.sent.at(-1)?.message.method).toBe('getSolanaAccount');
    } finally {
      vi.useRealTimers();
    }
  });
});
