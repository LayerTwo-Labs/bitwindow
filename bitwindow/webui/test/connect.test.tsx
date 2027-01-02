import { locks } from 'node:worker_threads';
import 'fake-indexeddb/auto';
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Approve, ConnectPopup } from '@/components/connect';
import { channel, errorCode } from '@/lib/connect/protocol';
import { ecash } from '@/lib/ticker';

const site = 'https://sidepot.cash';

const fake = vi.hoisted(() => ({
  network: 'signet',
  sidechains: [] as { title: string; slot: number }[],
  state: { status: 'loading' } as { status: string; [key: string]: unknown },
}));

vi.mock('@/lib/mode', async (original) => ({ ...(await original<typeof import('@/lib/mode')>()), publicMode: true }));
vi.mock('@/lib/queries', async (original) => ({
  ...(await original<typeof import('@/lib/queries')>()),
  useNetwork: () => ({ id: 'signet', name: 'Signet', ticker: ecash }),
}));
vi.mock('@/lib/rpc', async (original) => ({
  ...(await original<typeof import('@/lib/rpc')>()),
  usePublicSession: () => ({
    walletNetwork: async () => fake.network,
    snapshot: () => fake.state,
    subscribe: () => () => {},
    prepareAccount: () => {},
  }),
}));

const opener = { postMessage: vi.fn() };

const fromSite = (data: unknown, origin = site, source: unknown = opener) =>
  act(() => {
    window.dispatchEvent(new MessageEvent('message', { data, origin, source: source as Window }));
  });

const responses = () =>
  opener.postMessage.mock.calls.map(([message]) => message as { type: string; id?: string; error?: { code: number }; result?: unknown });

function openSession() {
  fake.state = {
    status: 'open',
    walletId: 'w1',
    vault: { wallets: () => [{ id: 'w1', view: { name: 'Main' } }], refresh: async () => {} },
    wallet: {
      connect: { siteKeys: async () => new Uint8Array(32).fill(1), watchSites: async () => {}, activeSidechains: async () => fake.sidechains, signIn: async () => new Uint8Array(64).fill(2) },
      previewSend: async () => ({ feeSats: 226n, totalSats: 25_000_226n }),
      send: async () => 'ab'.repeat(32),
      feeRate: async () => 1,
    },
  };
}

const request = (id: string, method: string, params: unknown) => fromSite({ channel, type: 'request', id, method, params });

describe('ConnectPopup', () => {
  beforeEach(() => {
    Object.defineProperty(navigator, 'locks', { value: locks, configurable: true });
    Object.defineProperty(window, 'opener', { value: opener, configurable: true });
    opener.postMessage.mockClear();
    fake.network = 'signet';
    fake.sidechains = [{ title: 'Thunder', slot: 9 }];
    fake.state = { status: 'loading' };
  });
  afterEach(cleanup);

  it.each([
    ['regtest', 'open'],
    ['regtest', 'signedOut'],
    ['unknown', 'open'],
  ])('says ready, and on %s while %s answers 4900 and shows nothing', async (network, status) => {
    fake.network = network;
    openSession();
    fake.state.status = status;
    const { container } = render(<ConnectPopup />);
    expect(responses()[0]).toEqual({ channel, type: 'ready' });
    await fromSite({ channel, type: 'hello' });
    await request('1', 'connect', { chains: ['l1'] });
    await waitFor(() => expect(responses()).toContainEqual(expect.objectContaining({ id: '1', error: expect.objectContaining({ code: 4900 }) })));
    expect(container.textContent).toBe('');
  });

  it('shows the sign-in page and answers 4900 while signed out', async () => {
    fake.state = { status: 'signedOut' };
    render(<ConnectPopup />);
    await screen.findByRole('heading', { name: 'Welcome to BitWindow' });
    await fromSite({ channel, type: 'hello' });
    await request('1', 'getAddress', { chain: 'l1' });
    await waitFor(() => expect(responses().at(-1)).toMatchObject({ id: '1', error: { code: errorCode.disconnected } }));
  });

  it('shows the connect screen and its sheets, and gives 4001 on Reject', async () => {
    openSession();
    render(<ConnectPopup />);
    await fromSite({ channel, type: 'hello' });
    await request('1', 'connect', { chains: ['l1', 'thunder'] });
    await screen.findByRole('heading', { name: 'Connect Site' });
    for (const text of ['Site', 'sidepot.cash', 'Wallet', 'Main', 'What This Site Can Do', 'Allowed Chains', 'eCash', 'L1', 'Thunder', 'Slot 9']) {
      expect(screen.getByText(text)).toBeTruthy();
    }
    fireEvent.click(screen.getByRole('button', { name: 'Use a unique ID for this site' }));
    await screen.findByRole('heading', { name: 'Unique Site ID Key' });
    fireEvent.click(screen.getByRole('button', { name: 'Done' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Read receive addresses for listed chains' }));
    await screen.findByRole('heading', { name: 'Receive Addresses' });
    fireEvent.keyDown(document, { key: 'Escape' });
    fireEvent.click(await screen.findByRole('button', { name: 'Request payments and signatures for your approval' }));
    await screen.findByRole('heading', { name: 'Payments and Signatures' });
    fireEvent.click(screen.getByRole('button', { name: 'Done' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Reject' }));
    await waitFor(() => expect(responses().at(-1)).toMatchObject({ id: '1', error: { code: errorCode.userRejected } }));
    expect(screen.queryByRole('heading', { name: 'Connect Site' })).toBeNull();
  });

  it.each([
    ['signet', [{ title: 'BitNames', slot: 0 }, { title: 'BitAssets', slot: 4 }]],
    ['ecash', [{ title: 'Sidepot', slot: 0 }, { title: 'Other Chain', slot: 200 }]],
  ])('connects and signs in on %s with the sidechains of its enforcer', async (network, sidechains) => {
    const origin = `https://${network}.example`;
    fake.network = network;
    fake.sidechains = sidechains;
    openSession();
    render(<ConnectPopup />);
    const approve = async (name: string) => {
      await screen.findByRole('button', { name });
      await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name }).disabled).toBe(false), { timeout: 1500 });
      fireEvent.click(screen.getByRole('button', { name }));
    };
    await fromSite({ channel, type: 'hello' }, origin);
    const names = sidechains.map((s) => s.title.toLowerCase());
    await fromSite({ channel, type: 'request', id: '1', method: 'connect', params: { chains: ['l1', 'thunder', ...names] } }, origin);
    await screen.findByText('eCash');
    for (const { title, slot } of sidechains) {
      expect(screen.getByText(title)).toBeTruthy();
      expect(screen.getByText(`Slot ${slot}`)).toBeTruthy();
    }
    expect(screen.queryByText('Thunder')).toBeNull();
    await approve('Connect');
    await waitFor(() => expect(responses().at(-1)).toMatchObject({ id: '1', result: { network, chains: ['l1', ...[...names].sort()] } }));
    await fromSite({ channel, type: 'request', id: '2', method: 'signIn', params: { statement: 'Hello', nonce: 'abcd1234' } }, origin);
    await approve('Sign In');
    await waitFor(() => expect(responses().at(-1)).toMatchObject({ id: '2', result: { text: expect.stringContaining(`Network: ${network}\n`) } }));
  });

  it('keeps Connect off for 500 ms, then connects and sends grantChanged', async () => {
    openSession();
    render(<ConnectPopup />);
    await fromSite({ channel, type: 'hello' });
    await request('1', 'connect', { chains: ['l1'] });
    const button = await screen.findByRole<HTMLButtonElement>('button', { name: 'Connect' });
    expect(button.disabled).toBe(true);
    await act(() => window.dispatchEvent(new Event('focus')));
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Connect' }).disabled).toBe(false), { timeout: 1500 });
    fireEvent.click(screen.getByRole('button', { name: 'Connect' }));
    await waitFor(() => expect(responses().at(-1)).toMatchObject({ id: '1', result: { network: 'signet', chains: ['l1'], identityKey: '01'.repeat(32) } }));
    expect(responses()).toContainEqual({ channel, type: 'event', name: 'grantChanged', data: { chains: ['l1'] } });
    expect(opener.postMessage.mock.calls.filter(([m]) => m.type !== 'ready').every(([, target]) => target === site)).toBe(true);
  });
});

describe('Approve', () => {
  afterEach(cleanup);

  it('shows each field of a payment', () => {
    const prompt = { kind: 'payment', chain: 'l1', to: 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx', amountSats: 25_000_000n, feeSats: 226n, totalSats: 25_000_226n } as const;
    render(<Approve asked={{ prompt, busy: false, resolve: () => {} }} host="sidepot.cash" walletName="Main" />);
    screen.getByRole('heading', { name: 'Approve Payment' });
    for (const text of ['To', 'tb1qw508d6…xw7kxpjzsx', 'Requested By', 'sidepot.cash', 'Chain', 'eCash', 'Fee', 'Total', 'Pay', 'Reject']) {
      expect(screen.getByText(text)).toBeTruthy();
    }
  });

  it('shows the enforcer title of the chain of a payment', () => {
    const prompt = { kind: 'payment', chain: 'bitnames', sidechain: { title: 'BitNames', slot: 0 }, to: 'receiver', amountSats: 1_000n, feeSats: 1n, totalSats: 1_001n } as const;
    render(<Approve asked={{ prompt, busy: false, resolve: () => {} }} host="sidepot.cash" walletName="Main" />);
    expect(screen.getByText('BitNames')).toBeTruthy();
    expect(screen.queryByText('eCash')).toBeNull();
  });

  it('shows the statement and the full text of a sign-in, and the full message of an address proof', () => {
    const text = 'sidepot.cash wants you to sign in with your BitWindow key:\nab';
    render(<Approve asked={{ prompt: { kind: 'signIn', statement: 'Sign in to Sidepot', text }, busy: false, resolve: () => {} }} host="sidepot.cash" walletName="Main" />);
    screen.getByRole('heading', { name: 'Sign In' });
    expect(screen.getByText('Sign in to Sidepot')).toBeTruthy();
    expect(screen.getByText((_, el) => el?.textContent === text && el.children.length === 0)).toBeTruthy();
    cleanup();
    render(
      <Approve
        asked={{ prompt: { kind: 'signMessage', address: 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx', message: 'I own this' }, busy: false, resolve: () => {} }}
        host="sidepot.cash"
        walletName="Main"
      />,
    );
    screen.getByRole('heading', { name: 'Sign Message' });
    for (const label of ['Address', 'Requested By', 'Message', 'I own this', 'Sign']) {
      expect(screen.getByText(label)).toBeTruthy();
    }
  });

  it('shows the Solana balance change and the fee, and turns Sign on after 500 ms', async () => {
    const prompt = { kind: 'solanaTransaction', effect: { changeSats: -25_000_010n, feeSats: 10n } } as const;
    const resolve = vi.fn();
    render(<Approve asked={{ prompt, busy: false, resolve }} host="seed.ecash.eu.com" walletName="Main" />);
    screen.getByRole('heading', { name: 'Sign Transaction' });
    for (const text of ['-0.2500,0010 ECX', 'Solana Balance Change', 'Requested By', 'seed.ecash.eu.com', 'Chain', 'Solana', 'Fee', '0.0000,0010 ECX', 'Reject']) {
      expect(screen.getByText(text)).toBeTruthy();
    }
    await act(() => window.dispatchEvent(new Event('focus')));
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Sign' }).disabled).toBe(false), { timeout: 1500 });
    fireEvent.click(screen.getByRole('button', { name: 'Sign' }));
    expect(resolve).toHaveBeenCalledWith(true);
  });

  it('keeps Sign off after a failed simulation, and shows why in place of the amount', async () => {
    const resolve = vi.fn();
    render(<Approve asked={{ prompt: { kind: 'solanaTransaction' }, busy: false, resolve }} host="seed.ecash.eu.com" walletName="Main" />);
    expect(screen.getByText('Could not simulate this transaction, so it cannot be signed.')).toBeTruthy();
    expect(screen.queryByText('Solana Balance Change')).toBeNull();
    await act(() => window.dispatchEvent(new Event('focus')));
    await new Promise((r) => setTimeout(r, 700));
    const sign = screen.getByRole<HTMLButtonElement>('button', { name: 'Sign' });
    expect(sign.disabled).toBe(true);
    fireEvent.click(sign);
    fireEvent.click(screen.getByRole('button', { name: 'Reject' }));
    expect(resolve.mock.calls).toEqual([[false]]);
  });
});
