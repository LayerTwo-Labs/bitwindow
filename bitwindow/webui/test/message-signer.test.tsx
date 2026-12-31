import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { MessageSignerPanel } from '@/components/message-signer';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/message-signer',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

const address = 'mnLFNzA8i3VBecKpDvDFhm9SMCkaSF6p1r';
const signature = `H${'A'.repeat(87)}`;

type Call = { method: string; request: Record<string, unknown> };

function setup({ activeWalletId = 'w1', hold }: { activeWalletId?: string; hold?: Promise<void> } = {}) {
  const calls: Call[] = [];
  const drivechaind = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      listWallets: () => ({ activeWalletId, wallets: [] }),
      getWalletStatus: () => ({ activeWalletId }),
    });
  });
  const bitwindowd = createRouterTransport(({ service }) => {
    service(WalletService, {
      async signMessage(req) {
        calls.push({ method: 'sign', request: { ...req } });
        await hold;
        if (req.message === 'locked' && calls.filter((c) => c.method === 'sign').length === 1) {
          throw new ConnectError('wallet is locked', Code.FailedPrecondition);
        }
        if (req.address.startsWith('2')) {
          throw new ConnectError(
            'Derive signing key: address 2N is a nested segwit address; this wallet cannot sign with it',
            Code.InvalidArgument,
          );
        }
        return { signature, publicKey: '02ab' };
      },
      async verifyMessage(req) {
        calls.push({ method: 'verify', request: { ...req } });
        await hold;
        if (req.signature === 'not base64') {
          throw new ConnectError('malformed base64 encoding', Code.InvalidArgument);
        }
        return { valid: req.signature === signature && req.message === 'hello' };
      },
    });
  });
  render(
    <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
      <MessageSignerPanel onClose={() => {}} />
    </RpcProvider>,
  );
  return calls;
}

async function ready() {
  await waitFor(() => expect(screen.getByRole('button', { name: 'Sign Message' })).toHaveProperty('disabled', false));
}

const sign = 0;
const verify = 1;
const input = (label: string, form: number) => screen.getAllByLabelText<HTMLInputElement>(label)[form];
const signOutput = () => input('Signature', sign);

function fillSign(addr: string, message: string) {
  fireEvent.change(input('Address', sign), { target: { value: addr } });
  fireEvent.change(input('Message', sign), { target: { value: message } });
}

async function openVerify() {
  fireEvent.click(screen.getByRole('tab', { name: 'Verify' }));
  await waitFor(() => expect(screen.getByRole('button', { name: 'Verify Message' })).toBeTruthy());
}

function fillVerify(addr: string, message: string, sig: string) {
  fireEvent.change(input('Address', verify), { target: { value: addr } });
  fireEvent.change(input('Message', verify), { target: { value: message } });
  fireEvent.change(input('Signature', verify), { target: { value: sig } });
}

describe('MessageSigner sign tab', () => {
  it('shows the Flutter titles and opens on the sign tab', async () => {
    setup();
    await ready();
    expect(screen.getByRole('tab', { name: 'Sign' }).getAttribute('aria-selected')).toBe('true');
    expect(screen.getByRole('heading', { name: 'Sign Message' })).toBeTruthy();
    expect(screen.getByText('Do not sign a message that is vague or random.')).toBeTruthy();
  });

  it('signs with the active wallet and the trimmed address', async () => {
    const calls = setup();
    await ready();
    fillSign(`  ${address}\n`, 'hello');
    fireEvent.click(screen.getByRole('button', { name: 'Sign Message' }));
    await waitFor(() => expect(signOutput().value).toBe(signature));
    expect(calls).toEqual([
      {
        method: 'sign',
        request: expect.objectContaining({ walletId: 'w1', message: 'hello', address }),
      },
    ]);
  });

  it('copies the signature', async () => {
    const writeText = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(window, 'isSecureContext', { value: true, configurable: true });
    Object.defineProperty(navigator, 'clipboard', { value: { writeText }, configurable: true });
    setup();
    await ready();
    fillSign(address, 'hello');
    fireEvent.click(screen.getByRole('button', { name: 'Sign Message' }));
    await waitFor(() => expect(signOutput().value).toBe(signature));
    fireEvent.click(screen.getAllByRole('button', { name: 'Copy signature' })[0]);
    await waitFor(() => expect(writeText).toHaveBeenCalledWith(signature));
  });

  it('drops the signature when the address or the message changes', async () => {
    setup();
    await ready();
    fillSign(address, 'hello');
    fireEvent.click(screen.getByRole('button', { name: 'Sign Message' }));
    await waitFor(() => expect(signOutput().value).toBe(signature));
    fireEvent.change(input('Message', sign), { target: { value: 'hello!' } });
    expect(signOutput().value).toBe('');
    fireEvent.change(input('Message', sign), { target: { value: 'hello' } });
    expect(signOutput().value).toBe('');
  });

  it('shows no signature for a message that changed during the call', async () => {
    let release = () => {};
    const hold = new Promise<void>((resolve) => {
      release = resolve;
    });
    const calls = setup({ hold });
    await ready();
    fillSign(address, 'hello');
    fireEvent.click(screen.getByRole('button', { name: 'Sign Message' }));
    await waitFor(() => expect(calls).toHaveLength(1));
    fireEvent.change(input('Message', sign), { target: { value: 'other' } });
    await act(async () => {
      release();
      await hold;
    });
    await waitFor(() => expect(screen.getByRole('button', { name: 'Sign Message' })).toHaveProperty('disabled', false));
    expect(signOutput().value).toBe('');
  });

  it('shows the server text for a failed sign and signs on the next try', async () => {
    setup();
    await ready();
    fillSign(address, 'locked');
    fireEvent.click(screen.getByRole('button', { name: 'Sign Message' }));
    expect((await screen.findByRole('alert')).textContent).toBe('Wallet is locked');
    fireEvent.click(screen.getByRole('button', { name: 'Sign Message' }));
    await waitFor(() => expect(signOutput().value).toBe(signature));
    expect(screen.queryByRole('alert')).toBeNull();
  });

  it('shows the server text for an address the wallet cannot sign with', async () => {
    setup();
    await ready();
    fillSign('2N1cRT2EpvvB1zDiA4hbUcuGdhtRYmXhvVe', 'hello');
    fireEvent.click(screen.getByRole('button', { name: 'Sign Message' }));
    expect((await screen.findByRole('alert')).textContent).toBe(
      'Derive signing key: address 2N is a nested segwit address; this wallet cannot sign with it',
    );
  });

  it('refuses without an active wallet', async () => {
    const calls = setup({ activeWalletId: '' });
    await ready();
    fillSign(address, 'hello');
    fireEvent.click(screen.getByRole('button', { name: 'Sign Message' }));
    expect((await screen.findByRole('alert')).textContent).toBe('No active wallet');
    expect(calls).toEqual([]);
  });
});

describe('MessageSigner verify tab', () => {
  it('verifies a good signature', async () => {
    const calls = setup();
    await ready();
    await openVerify();
    fillVerify(` ${address} `, 'hello', signature);
    fireEvent.click(screen.getByRole('button', { name: 'Verify Message' }));
    expect(await screen.findByText('Message verified')).toBeTruthy();
    expect(calls).toEqual([
      {
        method: 'verify',
        request: expect.objectContaining({ walletId: 'w1', message: 'hello', signature, publicKey: address }),
      },
    ]);
  });

  it('shows Invalid signature for a changed message, and drops the result on an edit', async () => {
    setup();
    await ready();
    await openVerify();
    fillVerify(address, 'hello?', signature);
    fireEvent.click(screen.getByRole('button', { name: 'Verify Message' }));
    expect(await screen.findByText('Invalid signature')).toBeTruthy();
    fireEvent.change(input('Signature', verify), { target: { value: `${signature}x` } });
    expect(screen.queryByText('Invalid signature')).toBeNull();
  });

  it('shows the server text for a malformed signature', async () => {
    setup();
    await ready();
    await openVerify();
    fillVerify(address, 'hello', 'not base64');
    fireEvent.click(screen.getByRole('button', { name: 'Verify Message' }));
    expect((await screen.findByRole('alert')).textContent).toBe('Malformed base64 encoding');
    expect(screen.queryByText('Invalid signature')).toBeNull();
  });

  it('keeps the sign tab fields when the tab changes', async () => {
    setup();
    await ready();
    fillSign(address, 'kept');
    await openVerify();
    fireEvent.click(screen.getByRole('tab', { name: 'Sign' }));
    expect(input('Message', sign).value).toBe('kept');
  });
});
