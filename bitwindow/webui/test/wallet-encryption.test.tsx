import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { WalletGate } from '@/components/shell';
import {
  ChangePasswordPanel,
  EncryptWalletPanel,
  RemoveEncryptionStep,
  UnlockWallet,
  useLockWallet,
} from '@/components/wallet-encryption';
import { WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useBalanceStream } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';

const push = vi.fn();
vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ replace: vi.fn(), push }), usePathname: () => '/' }));

afterEach(cleanup);

type Call = { method: string; body: Record<string, unknown> };

function setup(ui: ReactNode, password = 'pass', state = WalletState.UNLOCKED) {
  const calls: Call[] = [];
  const check = (method: string, body: Record<string, unknown>, typed?: string) => {
    calls.push({ method, body });
    if (typed !== undefined && typed !== password) {
      throw new ConnectError('incorrect password', Code.Unauthenticated);
    }
    return {};
  };
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      encryptWallet: (req) => check('encrypt', { password: req.password }),
      changePassword: (req) => check('change', { old: req.oldPassword, new: req.newPassword }, req.oldPassword),
      removeEncryption: (req) => check('remove', { password: req.password }, req.password),
      lockWallet: () => check('lock', {}),
      unlockWallet: (req) => check('unlock', { password: req.password }, req.password),
      getWalletStatus: () => ({ state, encrypted: state !== WalletState.NO_WALLET }),
    });
  });
  render(<RpcProvider transport={transport}>{ui}</RpcProvider>);
  return calls;
}

const type = (label: string, value: string) => fireEvent.change(screen.getByLabelText(label), { target: { value } });
const press = (name: string) => fireEvent.click(screen.getByRole('button', { name }));

describe('EncryptWalletPanel', () => {
  it('checks the fields, then encrypts', async () => {
    const onClose = vi.fn();
    const calls = setup(<EncryptWalletPanel onClose={vi.fn()} onBack={onClose} />);
    expect(screen.getByRole('region', { name: 'Encrypt Wallet' }).textContent).toContain(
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
    expect(calls).toEqual([{ method: 'encrypt', body: { password: 'new' } }]);
  });
});

describe('ChangePasswordPanel', () => {
  it('sends the old password and names a wrong one', async () => {
    const onClose = vi.fn();
    const calls = setup(<ChangePasswordPanel onClose={onClose} />);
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
    expect(calls.map((c) => c.body.old)).toEqual(['nope', 'pass']);
    expect(calls[1].body).toEqual({ old: 'pass', new: 'next' });
  });
});

describe('RemoveEncryptionStep', () => {
  it('asks for the password, removes the encryption and shows the done step', async () => {
    const onClose = vi.fn();
    const calls = setup(<RemoveEncryptionStep onClose={onClose} />);
    press('Remove Encryption');
    expect(screen.getByText('Please enter your password')).toBeTruthy();
    type('Current Password', 'nope');
    press('Remove Encryption');
    expect(await screen.findByText('Incorrect password')).toBeTruthy();
    type('Current Password', 'pass');
    press('Remove Encryption');
    expect(await screen.findByRole('heading', { name: 'Encryption Removed' })).toBeTruthy();
    press('Continue');
    expect(onClose).toHaveBeenCalled();
    expect(calls[1]).toEqual({ method: 'remove', body: { password: 'pass' } });
  });
});

function LockButton() {
  const lock = useLockWallet();
  return (
    <button type="button" onClick={() => void lock()}>
      Lock
    </button>
  );
}

describe('useLockWallet', () => {
  it('locks the wallet with no question', async () => {
    const calls = setup(<LockButton />);
    press('Lock');
    await waitFor(() => expect(calls).toEqual([{ method: 'lock', body: {} }]));
  });
});

describe('UnlockWallet', () => {
  it('clears a wrong password and unlocks with the right one', async () => {
    const calls = setup(<UnlockWallet />);
    expect(screen.getByRole('heading', { name: 'Unlock Your Wallet' })).toBeTruthy();
    press('Unlock');
    expect(screen.getByText('Please enter your password')).toBeTruthy();
    type('Password', 'nope');
    press('Unlock');
    expect(await screen.findByText('Incorrect password. Please try again.')).toBeTruthy();
    expect((screen.getByLabelText('Password') as HTMLInputElement).value).toBe('');
    type('Password', 'pass');
    press('Unlock');
    await waitFor(() => expect(calls).toHaveLength(2));
    expect(calls[1]).toEqual({ method: 'unlock', body: { password: 'pass' } });
  });
});

describe('WalletGate', () => {
  it('shows the unlock page while the wallet is locked', async () => {
    setup(<WalletGate path="/">page</WalletGate>, 'pass', WalletState.LOCKED);
    expect(await screen.findByText('Unlock Your Wallet')).toBeTruthy();
    expect(screen.queryByText('page')).toBeNull();
  });

  it('shows the no wallet card on a wallet page, but not on Home or the setup pages', async () => {
    setup(<WalletGate path="/send">page</WalletGate>, 'pass', WalletState.NO_WALLET);
    expect(await screen.findByText('You Need a Wallet to Send and Receive')).toBeTruthy();
    press('Generate Wallet New seed phrase');
    expect(push).toHaveBeenLastCalledWith('/wallet/generate');
    press('Paste Seed Phrase 12 or 24 words');
    expect(push).toHaveBeenLastCalledWith('/wallet/paste-seed');
    cleanup();
    setup(<WalletGate path="/wallet/generate">page</WalletGate>, 'pass', WalletState.NO_WALLET);
    expect(await screen.findByText('page')).toBeTruthy();
    cleanup();
    setup(<WalletGate path="/">page</WalletGate>, 'pass', WalletState.NO_WALLET);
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
    await waitFor(() => expect(screen.getByText('Unlock Your Wallet')).toBeTruthy());
  });
});

describe('password toggles', () => {
  it.each([
    ['Encrypt Wallet', <EncryptWalletPanel key="e" onClose={vi.fn()} />, 2],
    ['Change Password', <ChangePasswordPanel key="c" onClose={vi.fn()} />, 3],
    ['Remove Encryption', <RemoveEncryptionStep key="r" onClose={vi.fn()} />, 1],
  ])('%s has a hidden field with a toggle for each password', (_, ui, count) => {
    setup(ui);
    expect(screen.getAllByRole('button', { name: 'Show password' })).toHaveLength(count);
  });

  it('the unlock page has a toggle', () => {
    setup(<UnlockWallet />);
    expect(screen.getAllByRole('button', { name: 'Show password' })).toHaveLength(1);
  });
});
