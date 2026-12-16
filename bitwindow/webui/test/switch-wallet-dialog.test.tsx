import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { SwitchWalletDialog } from '@/components/switch-wallet-dialog';
import { walletPasswordHeader } from '@/components/wallet-password';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({ useRouter: () => ({ replace: vi.fn() }), usePathname: () => '/' }));

afterEach(cleanup);

function setup(password = 'pass') {
  const calls: { walletId: string; header: string | null }[] = [];
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      switchWallet(req, ctx) {
        const header = ctx.requestHeader.get(walletPasswordHeader);
        calls.push({ walletId: req.walletId, header });
        if (header !== btoa(password)) {
          throw new ConnectError('wrong wallet password', Code.PermissionDenied);
        }
        return {};
      },
    });
  });
  const onClose = vi.fn();
  render(
    <RpcProvider transport={transport}>
      <SwitchWalletDialog from="Main wallet" to={{ id: 'w2', name: 'Savings' }} onClose={onClose} />
    </RpcProvider>,
  );
  return { calls, onClose };
}

describe('SwitchWalletDialog', () => {
  it('shows both wallets and focuses the password', () => {
    setup();
    const dialog = screen.getByRole('dialog', { name: 'Switch wallet' });
    expect(dialog.getAttribute('aria-modal')).toBe('true');
    expect(dialog.textContent).toContain('BitWindow uses the wallet Savings for all balances, sends and deposits.');
    expect(dialog.textContent).toContain('Main wallet');
    expect(document.activeElement).toBe(screen.getByLabelText('Wallet password'));
  });

  it('closes on the close button with no call', () => {
    const { calls, onClose } = setup();
    fireEvent.click(screen.getByRole('button', { name: 'Close' }));
    expect(onClose).toHaveBeenCalled();
    expect(calls).toEqual([]);
  });

  it('closes on Escape and on the backdrop with no call', () => {
    const { calls, onClose } = setup();
    fireEvent.keyDown(screen.getByLabelText('Wallet password'), { key: 'Escape' });
    expect(onClose).toHaveBeenCalledTimes(1);
    const backdrop = screen.getByRole('dialog').parentElement as HTMLElement;
    fireEvent.mouseDown(backdrop);
    expect(onClose).toHaveBeenCalledTimes(2);
    expect(calls).toEqual([]);
  });

  it('keeps the focus inside the dialog', () => {
    setup();
    const close = screen.getByRole('button', { name: 'Close' });
    const submit = screen.getByRole('button', { name: 'Switch wallet' });
    submit.focus();
    fireEvent.keyDown(submit, { key: 'Tab' });
    expect(document.activeElement).toBe(close);
    fireEvent.keyDown(close, { key: 'Tab', shiftKey: true });
    expect(document.activeElement).toBe(submit);
  });

  it('stays open with the error after a wrong password', async () => {
    const { calls, onClose } = setup();
    const input = screen.getByLabelText('Wallet password') as HTMLInputElement;
    fireEvent.change(input, { target: { value: 'nope' } });
    fireEvent.click(screen.getByRole('button', { name: 'Switch wallet' }));
    expect(await screen.findByText('wrong wallet password')).toBeTruthy();
    expect(onClose).not.toHaveBeenCalled();
    expect(input.value).toBe('');
    expect(calls).toEqual([{ walletId: 'w2', header: btoa('nope') }]);
  });

  it('sends the password as base64 and closes on success', async () => {
    const { calls, onClose } = setup();
    fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: 'pass' } });
    fireEvent.click(screen.getByRole('button', { name: 'Switch wallet' }));
    await waitFor(() => expect(onClose).toHaveBeenCalled());
    expect(calls).toEqual([{ walletId: 'w2', header: btoa('pass') }]);
  });
});
