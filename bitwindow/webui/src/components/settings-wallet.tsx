'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { useRef, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { useMoney } from '@/components/news-parts';
import { ImportDescriptorDialog } from '@/components/import-descriptor-dialog';
import { CardError, GroupTitle, Row, Spinner } from '@/components/modern/parts';
import { createWalletPath } from '@/components/create-wallet';
import { generateWalletPath } from '@/components/no-wallet';
import { useSettingsPage } from '@/components/settings';
import { SmallButton, StepPage } from '@/components/settings-ui';
import { Button, cx, FieldLabel, InlineError, TextInput } from '@/components/ui';
import {
  ChangePasswordDialog,
  EncryptWalletDialog,
  LockWalletDialog,
  RemoveEncryptionDialog,
} from '@/components/wallet-encryption';
import { PlacePictureDialog, useWalletPicture } from '@/components/wallet-picture';
import { RestorePage } from '@/components/wallet-restore';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { WalletManagerService, type WalletMetadata, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { keys, useWalletStatus, useWallets } from '@/lib/queries';
import { usePhone } from '@/lib/phone';
import { usePhoneBack } from '@/lib/phone-back';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import { deleteBlockedReason, deleteWalletSubtitle, walletAvatarBackground } from '@/lib/settings';
import { picturePathOf } from '@/lib/wallet-picture';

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

/** Deletes the wallet. Delete stays off until the balance shows. */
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
      await manager.deleteWallet({ walletId: wallet.id });
    } catch (err) {
      setBusy(false);
      setError(`Could not delete ${wallet.name}: ${errorText(err)}`);
      return;
    }
    await queryClient.invalidateQueries();
    onDeleted();
  };
  return (
    <Dialog title={`Delete ${wallet.name}?`} onClose={onClose} onSubmit={() => void submit()} closable={!busy} className="w-[440px]">
      <p className="text-[13px] text-ink-2">{subtitle}</p>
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
      );
    } catch (err) {
      setBusy(false);
      setError(`Could not save ${wallet.name}: ${errorText(err)}`);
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
  usePhoneBack(usePhone(), '', page.close);
  const wallet = useBitwindowdClient(WalletService);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState<string | null>(null);
  const create = async () => {
    setBusy(true);
    setError(null);
    let data: Uint8Array;
    try {
      data = (await wallet.createBackup({})).backupData;
    } catch (err) {
      setBusy(false);
      setError(`Backup failed: ${errorText(err)}`);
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
        <InlineError>{error}</InlineError>
        <div className="flex justify-between gap-2">
          <Button variant="secondary" className="max-sm:hidden" onClick={page.close} disabled={busy}>
            ← Back
          </Button>
          <Button type="submit" className="ml-auto" busy={busy}>
            Create Backup
          </Button>
        </div>
      </form>
    </div>
  );
}

type EncryptionDialog = 'encrypt' | 'change' | 'lock' | 'remove';

/** The total balance of a wallet, such as "2.11000000 BTC". */
function useWalletTotal(walletId: string): string | null {
  const manager = useClient(WalletManagerService);
  const { coin } = useMoney();
  const balance = useQuery({
    queryKey: ['settings', 'walletBalance', walletId],
    queryFn: async () => {
      const b = await manager.getBalance({ walletId });
      return b.confirmedSats + b.unconfirmedSats + b.immatureSats;
    },
  });
  return balance.data === undefined ? null : coin(balance.data);
}

function WalletRow({ wallet, active, onClick }: { wallet: WalletMetadata; active: boolean; onClick: () => void }) {
  const total = useWalletTotal(wallet.id);
  const name = wallet.name || wallet.id;
  return (
    <Row
      leading={<WalletAvatar wallet={wallet} size={44} />}
      title={name}
      subtitle={[active ? 'Active' : null, total].filter(Boolean).join(' · ')}
      label={`Edit ${name}`}
      onClick={onClick}
    />
  );
}

/** The wallets, the encryption and the backup. */
export function SettingsWallet() {
  const router = useRouter();
  const page = useSettingsPage();
  const wallets = useWallets();
  const status = useWalletStatus();
  const [editing, setEditing] = useState<WalletMetadata | null>(null);
  const [importing, setImporting] = useState(false);
  const [dialog, setDialog] = useState<EncryptionDialog | null>(null);
  const list = wallets.data?.wallets ?? [];
  const known = status.data !== undefined && status.data.state !== WalletState.UNSPECIFIED;
  const encrypted = status.data?.encrypted === true;
  const close = () => setDialog(null);
  return (
    <div className="flex flex-col">
      <GroupTitle>Wallets</GroupTitle>
      <CardError error={wallets.error ? errorText(wallets.error) : null} />
      {list.map((w) => (
        <WalletRow key={w.id} wallet={w} active={w.id === wallets.data?.activeWalletId} onClick={() => setEditing(w)} />
      ))}
      <Row icon="plus" title="New Wallet" onClick={() => router.push(createWalletPath)} />
      <Row icon="key" title="Generate Wallet" onClick={() => router.push(generateWalletPath)} />
      <Row icon="fileText" title="Import Descriptor" onClick={() => setImporting(true)} />
      <GroupTitle>Encryption</GroupTitle>
      {!known ? (
        <div className="flex justify-center p-5">
          <Spinner />
        </div>
      ) : !encrypted ? (
        <Row
          icon="lock"
          title="Encrypt Wallet"
          subtitle="Protect your wallet with a password"
          onClick={() => setDialog('encrypt')}
        />
      ) : (
        <>
          <Row icon="iconPen" title="Change Password" onClick={() => setDialog('change')} />
          <Row icon="shield" title="Lock Wallet" onClick={() => setDialog('lock')} />
          <Row icon="x" title="Remove Encryption" onClick={() => setDialog('remove')} />
        </>
      )}
      <GroupTitle>Backup</GroupTitle>
      <Row icon="arrowDown" title="Create Backup" onClick={() => page.open(<BackupPage />)} />
      <Row icon="clockClockwise" title="Restore from Backup" onClick={() => page.open(<RestorePage />)} />
      {editing && <EditWalletDialog wallet={editing} wallets={list} onClose={() => setEditing(null)} />}
      {importing && <ImportDescriptorDialog onClose={() => setImporting(false)} />}
      {dialog === 'encrypt' && <EncryptWalletDialog onClose={close} />}
      {dialog === 'change' && <ChangePasswordDialog onClose={close} />}
      {dialog === 'lock' && <LockWalletDialog onClose={close} />}
      {dialog === 'remove' && <RemoveEncryptionDialog onClose={close} />}
    </div>
  );
}
