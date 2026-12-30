'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { Fields, PasswordField } from '@/components/modern/field';
import { Panel } from '@/components/modern/page';
import { Button, CardError } from '@/components/modern/parts';
import { Step } from '@/components/modern/step';
import { errorText } from '@/components/l1-overview';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { notifications } from '@/lib/notifications';
import { keys } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { isWrongPassword } from '@/lib/wallet-setup';

/** The way out of a panel: a back arrow over another panel, or a close button. */
type PanelExit = { onClose: () => void; onBack?: () => void };

function toast(title: string, kind: 'success' | 'error') {
  notifications.add({ title, content: '', kind });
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

function Footer({ error, label, busy, onClick }: { error: string | null; label: string; busy: boolean; onClick: () => void }) {
  return (
    <div className="flex flex-col gap-2">
      <CardError error={error} />
      <Button label={label} loading={busy} onClick={onClick} />
    </div>
  );
}

/** Asks for a password, then encrypts the wallet. */
export function EncryptWalletPanel({ onClose, onBack }: PanelExit) {
  const wallet = useClient(WalletManagerService);
  const [password, setPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const action = useWalletAction(() => {
    toast('Wallet encrypted', 'success');
    (onBack ?? onClose)();
  });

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
    <Panel
      title="Encrypt Wallet"
      onClose={onClose}
      onBack={onBack}
      busy={action.busy}
      footer={<Footer error={action.error} label="Encrypt Wallet" busy={action.busy} onClick={submit} />}
    >
      <Fields>
        <p className="line-clamp-4 text-[16px] leading-[1.25]">
          You will need to enter this password every time you start BitWindow.
        </p>
        <p className="line-clamp-[8] text-[14px] leading-[1.25] text-ink-2">
          WARNING: If you lose your password, you will need to restore your wallet using your seed phrase. Make sure
          to keep your seed phrase safe!
        </p>
        <PasswordField
          label="Password"
          placeholder="Enter a password"
          autoComplete="new-password"
          autoFocus
          value={password}
          onChange={setPassword}
        />
        <PasswordField
          label="Confirm Password"
          placeholder="Confirm password"
          autoComplete="new-password"
          value={confirm}
          onChange={setConfirm}
          onSubmit={submit}
        />
      </Fields>
    </Panel>
  );
}

/** Asks for the old and the new password of the wallet. */
export function ChangePasswordPanel({ onClose, onBack }: PanelExit) {
  const wallet = useClient(WalletManagerService);
  const [oldPassword, setOldPassword] = useState('');
  const [newPassword, setNewPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const action = useWalletAction(() => {
    toast('Password changed', 'success');
    (onBack ?? onClose)();
  });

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
      () => wallet.changePassword({ oldPassword, newPassword }),
      (err) => (isWrongPassword(err) ? 'Incorrect current password' : `Error changing password: ${errorText(err)}`),
    );
  };

  return (
    <Panel
      title="Change Password"
      onClose={onClose}
      onBack={onBack}
      busy={action.busy}
      footer={<Footer error={action.error} label="Change Password" busy={action.busy} onClick={submit} />}
    >
      <Fields>
        <p className="line-clamp-4 text-[14px] leading-[1.25] text-ink-2">
          Enter your current password and choose a new password for your wallet.
        </p>
        <PasswordField
          label="Current Encryption Password"
          placeholder="Enter your current encryption password"
          autoComplete="current-password"
          autoFocus
          value={oldPassword}
          onChange={setOldPassword}
        />
        <PasswordField
          label="New Encryption Password"
          placeholder="Choose a new encryption password"
          autoComplete="new-password"
          value={newPassword}
          onChange={setNewPassword}
        />
        <PasswordField
          label="Confirm New Encryption Password"
          placeholder="Confirm your new encryption password"
          autoComplete="new-password"
          value={confirm}
          onChange={setConfirm}
          onSubmit={submit}
        />
      </Fields>
    </Panel>
  );
}

/** Asks for the password, then takes the encryption off the wallet. A done step follows. */
export function RemoveEncryptionStep({ onClose }: { onClose: () => void }) {
  const wallet = useClient(WalletManagerService);
  const [password, setPassword] = useState('');
  const [removed, setRemoved] = useState(false);
  const action = useWalletAction(() => setRemoved(true));

  const submit = () => {
    if (password === '') {
      action.setError('Please enter your password');
      return;
    }
    void action.run(
      () => wallet.removeEncryption({ password }),
      (err) => (isWrongPassword(err) ? 'Incorrect password' : `Error removing encryption: ${errorText(err)}`),
    );
  };

  if (removed) {
    return <Step title="Encryption Removed" done buttons={<Button label="Continue" onClick={onClose} />} />;
  }
  return (
    <Step
      title="Remove Encryption"
      onBack={onClose}
      busy={action.busy}
      buttons={<Button label="Remove Encryption" destructive loading={action.busy} onClick={submit} />}
    >
      <PasswordField
        label="Current Password"
        placeholder="Enter your current password"
        autoComplete="current-password"
        autoFocus
        value={password}
        onChange={setPassword}
        error={action.error}
        onSubmit={submit}
      />
    </Step>
  );
}

/** Locks the encrypted wallet. A failure shows as a toast. */
export function useLockWallet(): () => Promise<void> {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  return async () => {
    try {
      await wallet.lockWallet({});
    } catch (err) {
      toast(`Could not lock the wallet: ${errorText(err)}`, 'error');
      return;
    }
    await queryClient.invalidateQueries({ queryKey: keys.walletStatus });
  };
}

/** The full page that opens a locked wallet. */
export function UnlockWallet() {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const unlock = async () => {
    if (busy) {
      return;
    }
    if (password === '') {
      setError('Please enter your password');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await wallet.unlockWallet({ password });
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
    <Step
      title="Unlock Your Wallet"
      buttons={<Button label="Unlock" loading={busy} onClick={() => void unlock()} />}
    >
      <PasswordField
        label="Password"
        placeholder="Enter your password"
        autoComplete="current-password"
        autoFocus
        value={password}
        onChange={setPassword}
        error={error}
        onSubmit={() => void unlock()}
      />
    </Step>
  );
}
