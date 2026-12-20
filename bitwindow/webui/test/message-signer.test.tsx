import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { MessageSigner } from '@/components/message-signer';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({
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
    service(WalletManagerService, { listWallets: () => ({ activeWalletId, wallets: [] }) });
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
            'derive signing key: address 2N is a nested segwit address; this wallet cannot sign with it',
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
      <MessageSigner />
    </RpcProvider>,
  );
  return calls;
}

async function ready() {
  await waitFor(() => expect(screen.getByRole('button', { name: 'Sign Message' })).toHaveProperty('disabled', false));
}

const signOutput = () => screen.getByPlaceholderText('Signature') as HTMLInputElement;
const byId = (id: string) => document.getElementById(id) as HTMLInputElement;
const field = (label: string, index: number) => screen.getAllByLabelText(label)[index] as HTMLInputElement;

function fillSign(addr: string, message: string) {
  fireEvent.change(field('Enter a Drivechain address (e.g. n2wxQmfexkjwEPgdD6iJA7T7RtzkrnHxhFc)', 0), {
    target: { value: addr },
  });
  fireEvent.change(screen.getByPlaceholderText('Message'), { target: { value: message } });
}

async function openVerify() {
  fireEvent.click(screen.getByRole('tab', { name: 'Verify Message' }));
  await waitFor(() =>
    expect(screen.getByRole('tab', { name: 'Verify Message' }).getAttribute('aria-selected')).toBe('true'),
  );
}

function fillVerify(addr: string, message: string, sig: string) {
  fireEvent.change(field('Enter a Drivechain address (e.g. n2wxQmfexkjwEPgdD6iJA7T7RtzkrnHxhFc)', 1), {
    target: { value: addr },
  });
  fireEvent.change(byId('verify-message-text'), { target: { value: message } });
  fireEvent.change(byId('verify-message-signature'), { target: { value: sig } });
}

describe('MessageSigner sign tab', () => {
  it('shows the Flutter titles and opens on the sign tab', async () => {
    setup();
    await ready();
    expect(screen.getByRole('tab', { name: 'Sign Message' }).getAttribute('aria-selected')).toBe('true');
    expect(screen.getByRole('heading', { name: 'Sign Message' })).toBeTruthy();
    expect(screen.getByText(/You can sign messages\/agreements with your addresses/)).toBeTruthy();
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
    expect(screen.queryByRole('button', { name: 'Copy signature' })).toBeNull();
    fillSign(address, 'hello');
    fireEvent.click(screen.getByRole('button', { name: 'Sign Message' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Copy signature' }));
    await waitFor(() => expect(writeText).toHaveBeenCalledWith(signature));
  });

  it('drops the signature when the address or the message changes', async () => {
    setup();
    await ready();
    fillSign(address, 'hello');
    fireEvent.click(screen.getByRole('button', { name: 'Sign Message' }));
    await waitFor(() => expect(signOutput().value).toBe(signature));
    fireEvent.change(screen.getByPlaceholderText('Message'), { target: { value: 'hello!' } });
    expect(signOutput().value).toBe('');
    fireEvent.change(screen.getByPlaceholderText('Message'), { target: { value: 'hello' } });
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
    fireEvent.change(screen.getByPlaceholderText('Message'), { target: { value: 'other' } });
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
    expect((await screen.findByRole('alert')).textContent).toBe('wallet is locked');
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
      'derive signing key: address 2N is a nested segwit address; this wallet cannot sign with it',
    );
  });

  it('refuses without an active wallet', async () => {
    const calls = setup({ activeWalletId: '' });
    await ready();
    fillSign(address, 'hello');
    fireEvent.click(screen.getByRole('button', { name: 'Sign Message' }));
    expect((await screen.findByRole('alert')).textContent).toBe('No active wallet');
    expect(calls).toHaveLength(0);
  });
});

describe('MessageSigner verify tab', () => {
  it('verifies a good signature', async () => {
    const calls = setup();
    await ready();
    await openVerify();
    expect(screen.getByText(/Enter the receiver's address, message/)).toBeTruthy();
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
    fireEvent.change(byId('verify-message-signature'), { target: { value: `${signature}x` } });
    expect(screen.queryByText('Invalid signature')).toBeNull();
  });

  it('shows the server text for a malformed signature', async () => {
    setup();
    await ready();
    await openVerify();
    fillVerify(address, 'hello', 'not base64');
    fireEvent.click(screen.getByRole('button', { name: 'Verify Message' }));
    expect((await screen.findByRole('alert')).textContent).toBe('malformed base64 encoding');
    expect(screen.queryByText('Invalid signature')).toBeNull();
  });

  it('keeps the sign tab fields when the tab changes', async () => {
    setup();
    await ready();
    fillSign(address, 'kept');
    await openVerify();
    fireEvent.click(screen.getByRole('tab', { name: 'Sign Message' }));
    expect((screen.getByPlaceholderText('Message') as HTMLTextAreaElement).value).toBe('kept');
  });
});
