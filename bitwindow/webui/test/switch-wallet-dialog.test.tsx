import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { SwitchWalletDialog } from '@/components/switch-wallet-dialog';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ replace: vi.fn() }), usePathname: () => '/' }));

afterEach(cleanup);

function setup(fail = false) {
  const calls: { walletId: string }[] = [];
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      switchWallet(req) {
        calls.push({ walletId: req.walletId });
        if (fail) {
          throw new ConnectError('wallet not found', Code.NotFound);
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
  it('shows both wallets', () => {
    setup();
    const dialog = screen.getByRole('dialog', { name: 'Switch wallet' });
    expect(dialog.getAttribute('aria-modal')).toBe('true');
    expect(dialog.textContent).toContain('BitWindow uses the wallet Savings for all balances, sends and deposits.');
    expect(dialog.textContent).toContain('Main wallet');
  });

  it('closes on the close button with no call', () => {
    const { calls, onClose } = setup();
    fireEvent.click(screen.getByRole('button', { name: 'Close' }));
    expect(onClose).toHaveBeenCalled();
    expect(calls).toEqual([]);
  });

  it('closes on Escape and on the backdrop with no call', () => {
    const { calls, onClose } = setup();
    fireEvent.keyDown(screen.getByRole('dialog'), { key: 'Escape' });
    expect(onClose).toHaveBeenCalledTimes(1);
    const backdrop = screen.getByRole('dialog').parentElement as HTMLElement;
    fireEvent.mouseDown(backdrop);
    expect(onClose).toHaveBeenCalledTimes(2);
    expect(calls).toEqual([]);
  });

  it('takes the focus on open, so Escape closes it', () => {
    const { onClose } = setup();
    expect(document.activeElement).toBe(screen.getByRole('dialog'));
    fireEvent.keyDown(document.activeElement as HTMLElement, { key: 'Escape' });
    expect(onClose).toHaveBeenCalledTimes(1);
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

  it('keeps the focus inside on a reverse tab from the dialog itself', () => {
    setup();
    const dialog = screen.getByRole('dialog');
    expect(document.activeElement).toBe(dialog);
    fireEvent.keyDown(dialog, { key: 'Tab', shiftKey: true });
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Switch wallet' }));
  });

  it('stays open with the error of a failed switch', async () => {
    const { calls, onClose } = setup(true);
    fireEvent.click(screen.getByRole('button', { name: 'Switch wallet' }));
    expect(await screen.findByText('wallet not found')).toBeTruthy();
    expect(onClose).not.toHaveBeenCalled();
    expect(calls).toEqual([{ walletId: 'w2' }]);
  });

  it('switches and closes on success', async () => {
    const { calls, onClose } = setup();
    fireEvent.click(screen.getByRole('button', { name: 'Switch wallet' }));
    await waitFor(() => expect(onClose).toHaveBeenCalled());
    expect(calls).toEqual([{ walletId: 'w2' }]);
  });
});
