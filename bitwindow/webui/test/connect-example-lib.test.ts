// @vitest-environment node

import { describe, expect, it, vi } from 'vitest';
import { BitWindowConnectError } from '../connect-client/bitwindow-connect.js';
import { connectSite, errorText } from '../connect-client/example';

const channel = 'bitwindow-connect/1';
const walletOrigin = 'https://wallet.example';

type Listener = (event: { data: unknown; origin: string; source: unknown }) => void;
type Sent = { type: string; id?: string; method?: string; params?: unknown };

function setup(blocked = false) {
  const listeners = new Set<Listener>();
  const sent: Sent[] = [];
  const popup = {
    closed: false,
    postMessage: (message: Sent) => sent.push(message),
    close() {
      this.closed = true;
    },
  };
  const open = vi.fn(() => {
    popup.closed = false;
    return blocked ? null : popup;
  });
  const win = {
    open,
    addEventListener: (_type: string, listener: Listener) => listeners.add(listener),
    removeEventListener: (_type: string, listener: Listener) => listeners.delete(listener),
    setInterval: (fn: () => void, ms: number) => setInterval(fn, ms),
    clearInterval: (id: ReturnType<typeof setInterval>) => clearInterval(id),
  } as unknown as Window;
  const fromWallet = (data: object) => {
    for (const listener of [...listeners]) {
      listener({ data: { channel, ...data }, origin: walletOrigin, source: popup });
    }
  };
  const button = Object.assign(new EventTarget(), { disabled: false });
  const onChains = vi.fn();
  const onError = vi.fn();
  const site = connectSite({
    button: button as unknown as HTMLButtonElement,
    walletOrigin,
    network: 'signet',
    chains: ['l1', 'sidepot'],
    onChains,
    onError,
    window: win,
  });
  const click = () => button.dispatchEvent(new Event('click'));
  const requests = () => sent.filter((m) => m.type === 'request');
  const answer = async (count: number, body: object) => {
    await vi.waitFor(() => expect(requests()).toHaveLength(count));
    fromWallet({ type: 'response', id: requests()[count - 1].id, ...body });
  };
  const connect = async (network = 'signet') => {
    click();
    fromWallet({ type: 'ready' });
    await answer(1, { result: { network, chains: ['l1'], identityKey: 'key' } });
    await vi.waitFor(() => expect(button.disabled).toBe(false));
  };
  return { site, popup, open, button, onChains, onError, click, requests, answer, connect, fromWallet };
}

describe('connect example', () => {
  it('opens the popup in the click, asks for chains by name, and sends nothing else', async () => {
    const t = setup();
    expect(t.open).not.toHaveBeenCalled();
    t.click();
    expect(t.open).toHaveBeenCalledOnce();
    expect(t.button.disabled).toBe(true);
    t.fromWallet({ type: 'ready' });
    await t.answer(1, { result: { network: 'signet', chains: ['l1', 'sidepot'], identityKey: 'key' } });
    await vi.waitFor(() => expect(t.onChains).toHaveBeenLastCalledWith(['l1', 'sidepot']));
    expect(t.requests()).toEqual([expect.objectContaining({ method: 'connect', params: { chains: ['l1', 'sidepot'] } })]);
    t.site.disconnect();
  });

  it('gets an address on a granted chain only', async () => {
    const t = setup();
    await t.connect();
    expect(await t.site.newAddress('thunder')).toBeUndefined();
    expect(t.requests()).toHaveLength(1);
    const address = t.site.newAddress('l1');
    await t.answer(2, { result: { address: 'tb1q' } });
    expect(await address).toBe('tb1q');
    t.site.disconnect();
  });

  it('shows the address limit and keeps the connection', async () => {
    const t = setup();
    await t.connect();
    const address = t.site.newAddress('l1');
    await t.answer(2, { error: { code: -32005, message: 'limit' } });
    expect(await address).toBeUndefined();
    expect(t.onError).toHaveBeenCalledWith('Too many unpaid addresses. Wait until a payment confirms.');
    expect(t.popup.closed).toBe(false);
    t.site.disconnect();
  });

  it('obeys grantChanged, and closes on walletChanged', async () => {
    const t = setup();
    await t.connect();
    t.fromWallet({ type: 'event', name: 'grantChanged', data: { chains: ['l1', 'thunder'] } });
    expect(t.onChains).toHaveBeenLastCalledWith(['l1', 'thunder']);
    t.fromWallet({ type: 'event', name: 'grantChanged', data: null });
    expect(t.onChains).toHaveBeenLastCalledWith([]);
    expect(await t.site.newAddress('l1')).toBeUndefined();
    expect(t.requests()).toHaveLength(1);
    t.fromWallet({ type: 'event', name: 'walletChanged', data: null });
    expect(t.popup.closed).toBe(true);
  });

  it('closes the popup on a refusal and on the wrong network', async () => {
    const refused = setup();
    refused.click();
    refused.fromWallet({ type: 'ready' });
    await refused.answer(1, { error: { code: 4001, message: 'no' } });
    await vi.waitFor(() => expect(refused.onError).toHaveBeenCalledWith('You refused the request.'));
    expect(refused.popup.closed).toBe(true);
    expect(refused.button.disabled).toBe(false);

    const mainnet = setup();
    await mainnet.connect('ecash');
    expect(mainnet.onError).toHaveBeenCalledWith('Change the wallet to signet.');
    expect(mainnet.onChains).not.toHaveBeenCalledWith(['l1']);
    expect(mainnet.popup.closed).toBe(true);
  });

  it('disconnects when the user closes the popup, and can connect again', async () => {
    const t = setup();
    await t.connect();
    const address = t.site.newAddress('l1');
    await vi.waitFor(() => expect(t.requests()).toHaveLength(2));
    t.popup.closed = true;
    expect(await address).toBeUndefined();
    expect(t.onChains).toHaveBeenLastCalledWith([]);
    t.click();
    expect(t.open).toHaveBeenCalledTimes(2);
    t.fromWallet({ type: 'ready' });
    await t.answer(3, { result: { network: 'signet', chains: ['l1'], identityKey: 'key' } });
    await vi.waitFor(() => expect(t.onChains).toHaveBeenLastCalledWith(['l1']));
    t.site.disconnect();
  });

  it('reports a blocked popup and an unknown error', async () => {
    const t = setup(true);
    t.click();
    await vi.waitFor(() => expect(t.onError).toHaveBeenCalledOnce());
    expect(t.button.disabled).toBe(false);
    expect(errorText(new BitWindowConnectError(-32603, 'x'))).toBe('The wallet could not do the request.');
    expect(errorText(new Error('x'))).toBe('The wallet could not do the request.');
  });
});
