import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { WalletGate } from '@/components/shell';
import {
  ChangePasswordDialog,
  EncryptWalletDialog,
  LockWalletDialog,
  RemoveEncryptionDialog,
  UnlockWallet,
} from '@/components/wallet-encryption';
import { walletPasswordHeader } from '@/components/wallet-password';
import { useBalanceStream } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({ useRouter: () => ({ replace: vi.fn(), push: vi.fn() }), usePathname: () => '/' }));

afterEach(cleanup);

type Call = { method: string; body: Record<string, unknown>; header: string | null };

function setup(ui: ReactNode, password = 'pass', state = WalletState.UNLOCKED) {
  const calls: Call[] = [];
  const check = (method: string, body: Record<string, unknown>, header: string | null) => {
    calls.push({ method, body, header });
    if (header !== null && header !== btoa(password)) {
      throw new ConnectError('wrong wallet password', Code.PermissionDenied);
    }
    return {};
  };
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      encryptWallet: (req, ctx) => check('encrypt', { password: req.password }, ctx.requestHeader.get(walletPasswordHeader)),
      changePassword: (req, ctx) =>
        check('change', { old: req.oldPassword, new: req.newPassword }, ctx.requestHeader.get(walletPasswordHeader)),
      removeEncryption: (req, ctx) => check('remove', { password: req.password }, ctx.requestHeader.get(walletPasswordHeader)),
      lockWallet: (_, ctx) => check('lock', {}, ctx.requestHeader.get(walletPasswordHeader)),
      unlockWallet: (req, ctx) => check('unlock', { password: req.password }, ctx.requestHeader.get(walletPasswordHeader)),
      getWalletStatus: () => ({ state, encrypted: state !== WalletState.NO_WALLET }),
    });
  });
  render(<RpcProvider transport={transport}>{ui}</RpcProvider>);
  return calls;
}

const type = (label: string, value: string) => fireEvent.change(screen.getByLabelText(label), { target: { value } });
const press = (name: string) => fireEvent.click(screen.getByRole('button', { name }));

describe('EncryptWalletDialog', () => {
  it('checks the fields, then encrypts with no header', async () => {
    const onClose = vi.fn();
    const calls = setup(<EncryptWalletDialog onClose={onClose} />);
    expect(screen.getByRole('dialog', { name: 'Encrypt Wallet' }).textContent).toContain(
      'You will need to enter this password every time you start BitWindow.',
    );
    press('Encrypt Wallet');
    expect(screen.getByText('Please enter a password')).toBeTruthy();
    type('Password', 'new');
    type('Confirm Password', 'other');
    press('Encrypt Wallet');
    expect(screen.getByText('Passwords do not match')).toBeTruthy();
    type('Confirm Password', 'new');
    press('Encrypt Wallet');
    await waitFor(() => expect(onClose).toHaveBeenCalled());
    expect(calls).toEqual([{ method: 'encrypt', body: { password: 'new' }, header: null }]);
  });
});

describe('ChangePasswordDialog', () => {
  it('sends the old password in the header and names a wrong one', async () => {
    const onClose = vi.fn();
    const calls = setup(<ChangePasswordDialog onClose={onClose} />);
    type('Current Encryption Password', 'pass');
    type('New Encryption Password', 'pass');
    type('Confirm New Encryption Password', 'pass');
    press('Change Password');
    expect(screen.getByText('New password must be different from old password')).toBeTruthy();
    type('Current Encryption Password', 'nope');
    type('New Encryption Password', 'next');
    type('Confirm New Encryption Password', 'next');
    press('Change Password');
    expect(await screen.findByText('Incorrect current password')).toBeTruthy();
    type('Current Encryption Password', 'pass');
    press('Change Password');
    await waitFor(() => expect(onClose).toHaveBeenCalled());
    expect(calls.map((c) => c.header)).toEqual([btoa('nope'), btoa('pass')]);
    expect(calls[1].body).toEqual({ old: 'pass', new: 'next' });
  });
});

describe('RemoveEncryptionDialog', () => {
  it('asks for the password and removes the encryption', async () => {
    const onClose = vi.fn();
    const calls = setup(<RemoveEncryptionDialog onClose={onClose} />);
    press('Remove Encryption');
    expect(screen.getByText('Please enter your password')).toBeTruthy();
    type('Current Password', 'nope');
    press('Remove Encryption');
    expect(await screen.findByText('Incorrect password')).toBeTruthy();
    type('Current Password', 'pass');
    press('Remove Encryption');
    await waitFor(() => expect(onClose).toHaveBeenCalled());
    expect(calls[1]).toEqual({ method: 'remove', body: { password: 'pass' }, header: btoa('pass') });
  });
});

describe('LockWalletDialog', () => {
  it('locks with the wallet password', async () => {
    const onClose = vi.fn();
    const calls = setup(<LockWalletDialog onClose={onClose} />);
    expect(document.activeElement).toBe(screen.getByLabelText('Wallet password'));
    type('Wallet password', 'pass');
    press('Lock');
    await waitFor(() => expect(onClose).toHaveBeenCalled());
    expect(calls).toEqual([{ method: 'lock', body: {}, header: btoa('pass') }]);
  });
});

describe('UnlockWallet', () => {
  it('clears a wrong password and unlocks with the right one', async () => {
    const calls = setup(<UnlockWallet />);
    expect(screen.getByText('Decrypt Your Wallet')).toBeTruthy();
    type('Password', 'nope');
    press('Decrypt Wallet');
    expect(await screen.findByText('Incorrect password. Please try again.')).toBeTruthy();
    expect((screen.getByLabelText('Password') as HTMLInputElement).value).toBe('');
    type('Password', 'pass');
    press('Decrypt Wallet');
    await waitFor(() => expect(calls).toHaveLength(2));
    expect(calls[1]).toEqual({ method: 'unlock', body: { password: 'pass' }, header: btoa('pass') });
  });
});

describe('WalletGate', () => {
  it('shows the unlock page while the wallet is locked', async () => {
    setup(<WalletGate path="/">page</WalletGate>, 'pass', WalletState.LOCKED);
    expect(await screen.findByText('Decrypt Your Wallet')).toBeTruthy();
    expect(screen.queryByText('page')).toBeNull();
  });

  it('shows the no wallet card, but not on the setup pages', async () => {
    setup(<WalletGate path="/">page</WalletGate>, 'pass', WalletState.NO_WALLET);
    expect(await screen.findByText('You need a wallet to send and receive')).toBeTruthy();
    expect(screen.getByRole('link', { name: 'Generate wallet' }).getAttribute('href')).toBe('/wallet/generate');
    expect(screen.getByRole('link', { name: 'Paste seed phrase' }).getAttribute('href')).toBe('/wallet/paste-seed');
    cleanup();
    setup(<WalletGate path="/wallet/generate">page</WalletGate>, 'pass', WalletState.NO_WALLET);
    expect(await screen.findByText('page')).toBeTruthy();
  });
});

describe('useBalanceStream', () => {
  it('shows the unlock page when the wallet locks somewhere else', async () => {
    let locked = false;
    const transport = createRouterTransport(({ service }) => {
      service(WalletManagerService, {
        async *watchBalance() {
          yield { walletId: 'w' };
          locked = true;
          yield { error: 'the wallet is locked' };
        },
        getWalletStatus: () => ({ state: locked ? WalletState.LOCKED : WalletState.UNLOCKED, encrypted: true }),
      });
    });
    function Stream() {
      useBalanceStream();
      return null;
    }
    render(
      <RpcProvider transport={transport}>
        <Stream />
        <WalletGate path="/">
          <p>overview</p>
        </WalletGate>
      </RpcProvider>,
    );
    await waitFor(() => expect(screen.getByText('Decrypt Your Wallet')).toBeTruthy());
  });
});

describe('password toggles', () => {
  it.each([
    ['Encrypt Wallet', <EncryptWalletDialog key="e" onClose={vi.fn()} />, 2],
    ['Change Encryption Password', <ChangePasswordDialog key="c" onClose={vi.fn()} />, 3],
    ['Remove Encryption', <RemoveEncryptionDialog key="r" onClose={vi.fn()} />, 1],
  ])('%s has a hidden field with a toggle for each password', (_, ui, count) => {
    setup(ui);
    expect(screen.getAllByRole('button', { name: 'Show password' })).toHaveLength(count);
  });

  it('the unlock page and the lock dialog have no toggle, as in BitWindow', () => {
    setup(
      <>
        <UnlockWallet />
        <LockWalletDialog onClose={vi.fn()} />
      </>,
    );
    expect(screen.queryByRole('button', { name: 'Show password' })).toBeNull();
  });
});
