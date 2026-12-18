'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { useRef, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { useMoney } from '@/components/news-parts';
import { generateWalletPath } from '@/components/no-wallet';
import { useSettingsPage } from '@/components/settings';
import { SettingsGroup, SettingsRow, SmallButton, StepPage } from '@/components/settings-ui';
import { Button, cx, FieldLabel, InlineError, TextInput } from '@/components/ui';
import {
  ChangePasswordDialog,
  EncryptWalletDialog,
  LockWalletDialog,
  RemoveEncryptionDialog,
} from '@/components/wallet-encryption';
import { WalletPasswordField, withWalletPassword } from '@/components/wallet-password';
import { PlacePictureDialog, useWalletPicture } from '@/components/wallet-picture';
import { RestorePage } from '@/components/wallet-restore';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { WalletManagerService, type WalletMetadata, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { keys, useWalletStatus, useWallets } from '@/lib/queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import { deleteBlockedReason, deleteWalletSubtitle, walletAvatarBackground } from '@/lib/settings';
import { picturePathOf } from '@/lib/wallet-picture';
import { isWrongPassword } from '@/lib/wallet-setup';

function AvatarCircle({ gradientJson, picture, size }: { gradientJson: string; picture: string | null; size: number }) {
  const background = picture ? null : walletAvatarBackground(gradientJson, size);
  return (
    <span
      aria-hidden="true"
      className={cx('inline-block shrink-0 rounded-full bg-sunken', picture && 'bg-cover bg-center')}
      style={{
        width: size,
        height: size,
        ...(picture ? { backgroundImage: `url("${picture}")` } : background ? { backgroundImage: background } : {}),
      }}
    />
  );
}

/** The picture the user chose for the wallet, or its generated avatar. */
export function WalletAvatar({ wallet, size }: { wallet: WalletMetadata; size: number }) {
  return <AvatarCircle gradientJson={wallet.gradientJson} picture={useWalletPicture(wallet)} size={size} />;
}

/** Asks for the wallet password, then deletes the wallet. Delete stays off until the balance shows. */
function DeleteWalletDialog({ wallet, onClose, onDeleted }: { wallet: WalletMetadata; onClose: () => void; onDeleted: () => void }) {
  const manager = useClient(WalletManagerService);
  const { coin } = useMoney();
  const queryClient = useQueryClient();
  const balance = useQuery({
    queryKey: ['settings', 'walletBalance', wallet.id],
    queryFn: async () => {
      const b = await manager.getBalance({ walletId: wallet.id });
      return b.confirmedSats + b.unconfirmedSats + b.immatureSats;
    },
  });
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  let subtitle = '';
  if (balance.error) {
    subtitle = `Could not read the balance of ${wallet.name}: ${errorText(balance.error)}. Delete is off until the balance shows.`;
  } else if (balance.data !== undefined) {
    subtitle = deleteWalletSubtitle(wallet.name, balance.data > 0 ? coin(balance.data) : null);
  }
  const submit = async () => {
    setBusy(true);
    setError(null);
    try {
      await manager.deleteWallet({ walletId: wallet.id }, withWalletPassword(password));
    } catch (err) {
      setBusy(false);
      setPassword('');
      setError(isWrongPassword(err) ? 'Incorrect password' : `Could not delete ${wallet.name}: ${errorText(err)}`);
      return;
    }
    await queryClient.invalidateQueries();
    onDeleted();
  };
  return (
    <Dialog title={`Delete ${wallet.name}?`} onClose={onClose} onSubmit={() => void submit()} closable={!busy} className="w-[440px]">
      <p className="text-[13px] text-ink-2">{subtitle}</p>
      <WalletPasswordField id="delete-wallet-password" value={password} onChange={setPassword} readOnly={busy} />
      <InlineError>{error}</InlineError>
      <div className="flex justify-end gap-2">
        <Button variant="secondary" onClick={onClose} disabled={busy}>
          Cancel
        </Button>
        <Button type="submit" variant="danger" busy={busy} disabled={balance.data === undefined}>
          Delete wallet
        </Button>
      </div>
    </Dialog>
  );
}

type NewPicture = { png: Uint8Array; url: string };

/** Edits the name and the picture of a wallet, and offers to delete it. */
function EditWalletDialog({ wallet, wallets, onClose }: { wallet: WalletMetadata; wallets: WalletMetadata[]; onClose: () => void }) {
  const manager = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const saved = useWalletPicture(wallet);
  const fileInput = useRef<HTMLInputElement>(null);
  const [name, setName] = useState(wallet.name);
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [deleting, setDeleting] = useState(false);
  const [placing, setPlacing] = useState<File | null>(null);
  const [picture, setPicture] = useState<NewPicture | null>(null);
  const [removePicture, setRemovePicture] = useState(false);
  const blocked = deleteBlockedReason(wallets, wallet);
  const hasPicture = picturePathOf(wallet.gradientJson) !== '';
  const showsPicture = picture !== null || (hasPicture && !removePicture);
  const submit = async () => {
    const next = name.trim();
    if (next === '' || busy) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await manager.updateWalletMetadata(
        {
          walletId: wallet.id,
          name: next,
          gradientJson: wallet.gradientJson,
          picturePng: picture?.png,
          removePicture: picture === null && removePicture,
        },
        withWalletPassword(password),
      );
    } catch (err) {
      setBusy(false);
      setPassword('');
      setError(isWrongPassword(err) ? 'Incorrect password' : `Could not save ${wallet.name}: ${errorText(err)}`);
      return;
    }
    await queryClient.invalidateQueries({ queryKey: keys.wallets });
    onClose();
  };
  if (deleting) {
    return <DeleteWalletDialog wallet={wallet} onClose={() => setDeleting(false)} onDeleted={onClose} />;
  }
  if (placing) {
    return (
      <PlacePictureDialog
        file={placing}
        onClose={() => setPlacing(null)}
        onUse={(png, url) => {
          setPicture({ png, url });
          setRemovePicture(false);
          setPlacing(null);
        }}
      />
    );
  }
  return (
    <Dialog title="Edit wallet" onClose={onClose} onSubmit={() => void submit()} closable={!busy} className="w-[440px]">
      <div className="flex items-start gap-4">
        <AvatarCircle
          gradientJson={wallet.gradientJson}
          picture={picture?.url ?? (removePicture ? null : saved)}
          size={48}
        />
        <div className="flex min-w-0 flex-1 flex-col gap-2">
          <div className="flex flex-wrap gap-2">
            <SmallButton variant="secondary" disabled={busy} onClick={() => fileInput.current?.click()}>
              Change picture
            </SmallButton>
            {showsPicture && (
              <SmallButton
                variant="ghost"
                disabled={busy}
                onClick={() => {
                  setPicture(null);
                  setRemovePicture(true);
                }}
              >
                Remove
              </SmallButton>
            )}
          </div>
          <p className="text-[12px] text-ink-2">Set your own picture avatar to remember this wallet by.</p>
          <input
            ref={fileInput}
            type="file"
            accept="image/*"
            aria-label="Wallet picture file"
            className="hidden"
            onChange={(e) => {
              const file = e.target.files?.[0];
              e.target.value = '';
              if (file) {
                setPlacing(file);
              }
            }}
          />
        </div>
      </div>
      <div>
        <FieldLabel htmlFor="wallet-name">Wallet name</FieldLabel>
        <TextInput
          id="wallet-name"
          placeholder="Wallet name"
          autoFocus
          value={name}
          readOnly={busy}
          onChange={(e) => setName(e.target.value)}
        />
      </div>
      <WalletPasswordField id="edit-wallet-password" value={password} onChange={setPassword} readOnly={busy} />
      <InlineError>{error}</InlineError>
      <div className="h-px bg-line" />
      <div className="flex flex-wrap items-center justify-between gap-2">
        <Button variant="ghost" className="text-negative enabled:text-negative" disabled={blocked !== null || busy} onClick={() => setDeleting(true)}>
          Delete wallet
        </Button>
        <div className="flex gap-2">
          <Button variant="secondary" onClick={onClose} disabled={busy}>
            Cancel
          </Button>
          <Button type="submit" busy={busy} disabled={name.trim() === ''}>
            Save
          </Button>
        </div>
      </div>
      {blocked && <p className="text-[12px] text-ink-2">{blocked}</p>}
    </Dialog>
  );
}

function backupFileName(now: Date): string {
  const pad = (n: number) => `${n}`.padStart(2, '0');
  const date = `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`;
  const time = `${pad(now.getHours())}-${pad(now.getMinutes())}-${pad(now.getSeconds())}`;
  return `bitwindow-backup-${date}_${time}.zip`;
}

/** Makes a ZIP of all wallet files and multisig data, and downloads it. */
export function BackupPage() {
  const page = useSettingsPage();
  const wallet = useBitwindowdClient(WalletService);
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState<string | null>(null);
  const create = async () => {
    setBusy(true);
    setError(null);
    let data: Uint8Array;
    try {
      data = (await wallet.createBackup({}, withWalletPassword(password))).backupData;
    } catch (err) {
      setBusy(false);
      setPassword('');
      setError(isWrongPassword(err) ? 'Incorrect password' : `Backup failed: ${errorText(err)}`);
      return;
    }
    const name = backupFileName(new Date());
    const url = URL.createObjectURL(new Blob([data as BlobPart], { type: 'application/zip' }));
    const link = document.createElement('a');
    link.href = url;
    link.download = name;
    link.click();
    URL.revokeObjectURL(url);
    setBusy(false);
    setPassword('');
    setSaved(name);
  };
  if (saved) {
    return (
      <StepPage
        state="done"
        title="Backup complete!"
        subtitle="Your wallet has been backed up successfully."
        detail={saved}
        onBack={page.close}
        buttons={<Button onClick={page.close}>Complete</Button>}
      />
    );
  }
  return (
    <div className="flex min-h-0 flex-1 flex-col items-center overflow-y-auto">
      <form
        className="flex w-full max-w-[600px] flex-col gap-4 py-4"
        onSubmit={(e) => {
          e.preventDefault();
          void create();
        }}
      >
        <div className="flex flex-col gap-2 text-center">
          <h1 className="text-[20px] font-semibold sm:text-[24px]">Backup your wallet</h1>
          <p className="text-[13px] text-ink-2">
            Create a secure backup of your wallet. This includes your master seed, all sidechain wallets, multisig
            configurations, and transaction history.
          </p>
        </div>
        <div className="flex flex-col gap-3 rounded-card bg-surface p-4">
          <div className="text-[13px] font-semibold">What will be backed up:</div>
          <ul className="flex list-disc flex-col gap-1.5 pl-5 text-[13px]">
            <li>Master wallet and all derived keys</li>
            <li>All sidechain wallet seeds</li>
            <li>Multisig group configurations</li>
            <li>Transaction history and notes</li>
          </ul>
        </div>
        <WalletPasswordField id="backup-password" value={password} onChange={setPassword} readOnly={busy} />
        <InlineError>{error}</InlineError>
        <div className="flex justify-between gap-2">
          <Button variant="secondary" onClick={page.close} disabled={busy}>
            ← Back
          </Button>
          <Button type="submit" busy={busy}>
            Create Backup
          </Button>
        </div>
      </form>
    </div>
  );
}

type EncryptionDialog = 'encrypt' | 'change' | 'lock' | 'remove';

export function SettingsWallet() {
  const router = useRouter();
  const page = useSettingsPage();
  const wallets = useWallets();
  const status = useWalletStatus();
  const [editing, setEditing] = useState<WalletMetadata | null>(null);
  const [dialog, setDialog] = useState<EncryptionDialog | null>(null);
  const list = wallets.data?.wallets ?? [];
  const known = status.data !== undefined && status.data.state !== WalletState.UNSPECIFIED;
  const encrypted = status.data?.encrypted === true;
  const close = () => setDialog(null);
  return (
    <div className="flex flex-col gap-4">
      <SettingsGroup title="Wallets">
        {list.length === 0 ? (
          <SettingsRow label="No wallets" description="Create one to get started" />
        ) : (
          list.map((w) => (
            <SettingsRow
              key={w.id}
              leading={<WalletAvatar wallet={w} size={24} />}
              label={w.name || w.id}
              description={w.id === wallets.data?.activeWalletId ? 'Active wallet' : null}
              trailing={
                <SmallButton variant="secondary" aria-label={`Edit ${w.name || w.id}`} onClick={() => setEditing(w)}>
                  Edit
                </SmallButton>
              }
            />
          ))
        )}
        <SettingsRow
          label="New wallet"
          description="Add another wallet to this node"
          trailing={<SmallButton onClick={() => router.push(generateWalletPath)}>Create</SmallButton>}
        />
      </SettingsGroup>
      <SettingsGroup title="Encryption">
        {!known ? (
          <SettingsRow label="Wallet encryption" trailing={<span className="text-[12px] text-ink-2">…</span>} />
        ) : !encrypted ? (
          <SettingsRow
            label="Wallet encryption"
            description="Protect your wallet with a password"
            trailing={<SmallButton onClick={() => setDialog('encrypt')}>Encrypt</SmallButton>}
          />
        ) : (
          <>
            <SettingsRow
              label="Wallet encryption"
              description="This wallet is encrypted"
              descriptionTone="success"
              trailing={
                <SmallButton variant="secondary" onClick={() => setDialog('change')}>
                  Change password
                </SmallButton>
              }
            />
            <SettingsRow
              label="Lock wallet"
              description="Close the wallet until you type the password"
              trailing={
                <SmallButton variant="secondary" onClick={() => setDialog('lock')}>
                  Lock
                </SmallButton>
              }
            />
            <SettingsRow
              label="Remove encryption"
              description="Store the wallet unencrypted again"
              destructive
              trailing={
                <SmallButton variant="danger" onClick={() => setDialog('remove')}>
                  Remove
                </SmallButton>
              }
            />
          </>
        )}
      </SettingsGroup>
      <SettingsGroup title="Backup">
        <SettingsRow
          label="Create backup"
          description="Writes a ZIP of all wallet files and multisig data"
          trailing={<SmallButton onClick={() => page.open(<BackupPage />)}>Back up</SmallButton>}
        />
        <SettingsRow
          label="Restore from backup"
          description="Reads a local backup file back into this node"
          trailing={
            <SmallButton variant="secondary" onClick={() => page.open(<RestorePage />)}>
              Restore
            </SmallButton>
          }
        />
      </SettingsGroup>
      {editing && <EditWalletDialog wallet={editing} wallets={list} onClose={() => setEditing(null)} />}
      {dialog === 'encrypt' && <EncryptWalletDialog onClose={close} />}
      {dialog === 'change' && <ChangePasswordDialog onClose={close} />}
      {dialog === 'lock' && <LockWalletDialog onClose={close} />}
      {dialog === 'remove' && <RemoveEncryptionDialog onClose={close} />}
    </div>
  );
}
