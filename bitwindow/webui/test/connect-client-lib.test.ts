// @vitest-environment node

import { describe, expect, it, vi } from 'vitest';
import { BitWindowConnect, BitWindowConnectError } from '../connect-client/bitwindow-connect.js';

const channel = 'bitwindow-connect/1';
const walletOrigin = 'https://wallet.example';

type Listener = (event: { data: unknown; origin: string; source: unknown }) => void;

function fakeSite() {
  const listeners = new Set<Listener>();
  const popup = {
    closed: false,
    sent: [] as { message: { type: string; id?: string; method?: string }; target: string }[],
    postMessage(message: { type: string; id?: string }, target: string) {
      this.sent.push({ message, target });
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
    addEventListener: (_type: string, listener: Listener) => listeners.add(listener),
    removeEventListener: (_type: string, listener: Listener) => listeners.delete(listener),
    setInterval: (fn: () => void, ms: number) => setInterval(fn, ms),
    clearInterval: (id: ReturnType<typeof setInterval>) => clearInterval(id),
  };
  const fromWallet = (data: unknown, origin = walletOrigin, source: unknown = popup) => {
    for (const listener of [...listeners]) {
      listener({ data, origin, source });
    }
  };
  return { win: win as unknown as Window, popup, opened, fromWallet };
}

describe('connect client', () => {
  it('opens /connect, says hello after ready, and matches each response by id', async () => {
    const site = fakeSite();
    const opening = BitWindowConnect.open({ walletOrigin: `${walletOrigin}/any/path`, window: site.win });
    expect(site.opened).toEqual([`${walletOrigin}/connect`]);
    site.fromWallet({ channel, type: 'ready' }, 'https://evil.example');
    site.fromWallet({ channel, type: 'ready' }, walletOrigin, {});
    expect(site.popup.sent).toEqual([]);
    site.fromWallet({ channel, type: 'ready' });
    const wallet = await opening;
    expect(site.popup.sent).toEqual([{ message: { channel, type: 'hello' }, target: walletOrigin }]);

    const first = wallet.request({ method: 'getAddress', params: { chain: 'l1' } });
    const second = wallet.request({ method: 'signIn', params: { statement: 'x', nonce: 'abcd1234' } });
    await vi.waitFor(() => expect(site.popup.sent).toHaveLength(2));
    const id = site.popup.sent[1].message.id;
    site.fromWallet({ channel, type: 'response', id, result: { address: 'evil' } }, 'https://evil.example');
    site.fromWallet({ channel, type: 'response', id, result: { address: 'a' } });
    expect(await first).toEqual({ address: 'a' });
    await vi.waitFor(() => expect(site.popup.sent).toHaveLength(3));
    expect(site.popup.sent[2]).toMatchObject({ message: { method: 'signIn' }, target: walletOrigin });
    site.fromWallet({ channel, type: 'response', id: site.popup.sent[2].message.id, error: { code: 4001, message: 'no' } });
    await expect(second).rejects.toEqual(new BitWindowConnectError(4001, 'no'));
    wallet.close();
  });

  it('passes events to handlers, and fails open requests with 4900 when the popup closes', async () => {
    const site = fakeSite();
    const opening = BitWindowConnect.open({ walletOrigin, window: site.win });
    site.fromWallet({ channel, type: 'ready' });
    const wallet = await opening;
    const handler = vi.fn();
    const off = wallet.on('grantChanged', handler);
    site.fromWallet({ channel, type: 'event', name: 'grantChanged', data: null });
    off();
    site.fromWallet({ channel, type: 'event', name: 'grantChanged', data: null });
    expect(handler).toHaveBeenCalledOnce();
    const open = wallet.request({ method: 'getAddress', params: { chain: 'l1' } });
    site.popup.closed = true;
    await expect(open).rejects.toMatchObject({ code: 4900 });
  });

  it('fails with 4900 when the browser blocks the popup', async () => {
    const site = fakeSite();
    const win = { ...site.win, open: () => null } as unknown as Window;
    await expect(BitWindowConnect.open({ walletOrigin, window: win })).rejects.toMatchObject({ code: 4900 });
  });
});
