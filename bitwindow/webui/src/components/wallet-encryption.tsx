'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { Button, FieldLabel, InlineError, SecretInput, TextInput } from '@/components/ui';
import { useWalletPassword, withWalletPassword } from '@/components/wallet-password';
import { keys } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { isWrongPassword } from '@/lib/wallet-setup';

const submitClass = 'h-[52px] w-full rounded-full text-[16px]';

function PasswordField({
  id,
  label,
  value,
  onChange,
  autoComplete,
  autoFocus,
  readOnly,
}: {
  id: string;
  label: string;
  value: string;
  onChange: (value: string) => void;
  autoComplete: 'current-password' | 'new-password';
  autoFocus?: boolean;
  readOnly?: boolean;
}) {
  return (
    <div>
      <FieldLabel htmlFor={id}>{label}</FieldLabel>
      <SecretInput
        id={id}
        autoComplete={autoComplete}
        autoFocus={autoFocus}
        readOnly={readOnly}
        value={value}
        onChange={(e) => onChange(e.target.value)}
      />
    </div>
  );
}

function useWalletAction(onDone: () => void) {
  const queryClient = useQueryClient();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const run = async (call: () => Promise<unknown>, failure: (err: unknown) => string) => {
    if (busy) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await call();
    } catch (err) {
      setError(failure(err));
      setBusy(false);
      return;
    }
    setBusy(false);
    onDone();
    await queryClient.invalidateQueries({ queryKey: keys.walletStatus });
  };
  return { busy, error, setError, run };
}

export function EncryptWalletDialog({ onClose }: { onClose: () => void }) {
  const wallet = useClient(WalletManagerService);
  const [password, setPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const action = useWalletAction(onClose);

  const submit = () => {
    if (password === '') {
      action.setError('Please enter a password');
      return;
    }
    if (password !== confirm) {
      action.setError('Passwords do not match');
      return;
    }
    void action.run(
      () => wallet.encryptWallet({ password }),
      (err) => `Error encrypting wallet: ${errorText(err)}`,
    );
  };

  return (
    <Dialog title="Encrypt Wallet" onClose={onClose} onSubmit={submit} closable={!action.busy}>
      <p className="text-[14px] leading-5 text-ink-2">Protect your wallet with a password</p>
      <div className="flex flex-col gap-2 rounded-control bg-sunken px-3 py-[13px] text-[13px] leading-4">
        <span>You will need to enter this password every time you start BitWindow.</span>
        <span className="text-ink-2">
          WARNING: If you lose your password, you will need to restore your wallet using your seed phrase. Make sure
          to keep your seed phrase safe!
        </span>
      </div>
      <PasswordField
        id="encrypt-password"
        autoComplete="new-password"
        label="Password"
        value={password}
        onChange={setPassword}
        autoFocus
        readOnly={action.busy}
      />
      <PasswordField
        id="encrypt-confirm"
        autoComplete="new-password"
        label="Confirm Password"
        value={confirm}
        onChange={setConfirm}
        readOnly={action.busy}
      />
      <InlineError>{action.error}</InlineError>
      <Button type="submit" busy={action.busy} className={submitClass}>
        Encrypt Wallet
      </Button>
    </Dialog>
  );
}

export function ChangePasswordDialog({ onClose }: { onClose: () => void }) {
  const wallet = useClient(WalletManagerService);
  const [oldPassword, setOldPassword] = useState('');
  const [newPassword, setNewPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const action = useWalletAction(onClose);

  const submit = () => {
    if (oldPassword === '') {
      action.setError('Please enter your current password');
      return;
    }
    if (newPassword === '') {
      action.setError('Please enter a new password');
      return;
    }
    if (newPassword !== confirm) {
      action.setError('New passwords do not match');
      return;
    }
    if (oldPassword === newPassword) {
      action.setError('New password must be different from old password');
      return;
    }
    void action.run(
      () => wallet.changePassword({ oldPassword, newPassword }, withWalletPassword(oldPassword)),
      (err) => (isWrongPassword(err) ? 'Incorrect current password' : `Error changing password: ${errorText(err)}`),
    );
  };

  return (
    <Dialog title="Change Encryption Password" onClose={onClose} onSubmit={submit} closable={!action.busy}>
      <p className="text-[14px] leading-5 text-ink-2">
        Enter your current password and choose a new password for your wallet.
      </p>
      <PasswordField
        id="change-old"
        autoComplete="current-password"
        label="Current Encryption Password"
        value={oldPassword}
        onChange={setOldPassword}
        autoFocus
        readOnly={action.busy}
      />
      <PasswordField
        id="change-new"
        autoComplete="new-password"
        label="New Encryption Password"
        value={newPassword}
        onChange={setNewPassword}
        readOnly={action.busy}
      />
      <PasswordField
        id="change-confirm"
        autoComplete="new-password"
        label="Confirm New Encryption Password"
        value={confirm}
        onChange={setConfirm}
        readOnly={action.busy}
      />
      <InlineError>{action.error}</InlineError>
      <Button type="submit" busy={action.busy} className={submitClass}>
        Change Password
      </Button>
    </Dialog>
  );
}

export function RemoveEncryptionDialog({ onClose }: { onClose: () => void }) {
  const wallet = useClient(WalletManagerService);
  const [password, setPassword] = useState('');
  const action = useWalletAction(onClose);

  const submit = () => {
    if (password === '') {
      action.setError('Please enter your password');
      return;
    }
    void action.run(
      () => wallet.removeEncryption({ password }, withWalletPassword(password)),
      (err) => (isWrongPassword(err) ? 'Incorrect password' : `Error removing encryption: ${errorText(err)}`),
    );
  };

  return (
    <Dialog title="Remove Encryption" onClose={onClose} onSubmit={submit} closable={!action.busy}>
      <PasswordField
        id="remove-password"
        autoComplete="current-password"
        label="Current Password"
        value={password}
        onChange={setPassword}
        autoFocus
        readOnly={action.busy}
      />
      <InlineError>{action.error}</InlineError>
      <Button type="submit" variant="danger" busy={action.busy} className={submitClass}>
        Remove Encryption
      </Button>
    </Dialog>
  );
}

export function LockWalletDialog({ onClose }: { onClose: () => void }) {
  const wallet = useClient(WalletManagerService);
  const walletPassword = useWalletPassword('lock-password', true);
  const action = useWalletAction(onClose);

  const submit = () => {
    const passwordOptions = walletPassword.take();
    void action.run(
      () => wallet.lockWallet({}, passwordOptions),
      (err) => `Could not lock the wallet: ${errorText(err)}`,
    );
  };

  return (
    <Dialog title="Lock Wallet" onClose={onClose} onSubmit={submit} closable={!action.busy}>
      <p className="text-[14px] leading-5 text-ink-2">Close the wallet until you type the password</p>
      {walletPassword.field}
      <InlineError>{action.error}</InlineError>
      <Button type="submit" busy={action.busy} className={submitClass}>
        Lock
      </Button>
    </Dialog>
  );
}

/** The full page that opens a locked wallet. */
export function UnlockWallet() {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const unlock = async () => {
    if (password === '') {
      setError('Please enter your password');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await wallet.unlockWallet({ password }, withWalletPassword(password));
    } catch (err) {
      setPassword('');
      setError(isWrongPassword(err) ? 'Incorrect password. Please try again.' : `Error unlocking wallet: ${errorText(err)}`);
      setBusy(false);
      return;
    }
    setBusy(false);
    await queryClient.invalidateQueries();
  };

  return (
    <form
      className="flex flex-1 flex-col items-center px-8 pt-10"
      onSubmit={(e) => {
        e.preventDefault();
        void unlock();
      }}
    >
      <h1 className="text-[24px] font-semibold">Decrypt Your Wallet</h1>
      <p className="mt-2 text-center text-[13px] text-ink-2">
        Your wallet is encrypted. Please enter your password to unlock it.
      </p>
      <div className="mt-10 flex w-[400px] max-w-full flex-col gap-2">
        <div>
          <FieldLabel htmlFor="unlock-password">Password</FieldLabel>
          <TextInput
            id="unlock-password"
            type="password"
            autoFocus
            readOnly={busy}
            value={password}
            onChange={(e) => setPassword(e.target.value)}
          />
        </div>
        <InlineError>{error}</InlineError>
      </div>
      <Button type="submit" busy={busy} className="mt-8 h-[52px] w-[400px] max-w-full rounded-full text-[16px]">
        Decrypt Wallet
      </Button>
    </form>
  );
}
