'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useRef, useState } from 'react';
import { createWalletPath } from '@/components/create-wallet';
import { ImportDescriptorStep } from '@/components/import-descriptor';
import { errorText } from '@/components/l1-overview';
import { ConfirmPanel } from '@/components/modern/ask';
import { Field } from '@/components/modern/field';
import { BulletLines } from '@/components/modern/lines';
import { Button, CardError, GroupTitle, IconCircle, Row, Spinner } from '@/components/modern/parts';
import { Step } from '@/components/modern/step';
import { generateWalletPath } from '@/components/no-wallet';
import { useSettingsAsk, useSettingsPage } from '@/components/settings';
import { cx } from '@/components/ui';
import { ChangePasswordPanel, EncryptWalletPanel, RemoveEncryptionStep, useLockWallet } from '@/components/wallet-encryption';
import { PlacePictureStep, useWalletPicture } from '@/components/wallet-picture';
import { RestorePage } from '@/components/wallet-restore';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { WalletManagerService, type WalletMetadata, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useAppRouter } from '@/lib/app-router';
import { walletActionInMode } from '@/lib/mode';
import { usePhone } from '@/lib/phone';
import { keys, useWalletStatus, useWallets } from '@/lib/queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import { folderPicker, type SaveFolder, saveInFolder } from '@/lib/save-folder';
import { deleteBlockedReason, deleteWalletSubtitle } from '@/lib/settings';
import { useMoney } from '@/lib/unit';
import { walletAvatarBackground } from '@/lib/wallet-gradient';
import { picturePathOf } from '@/lib/wallet-picture';

function AvatarCircle({
  gradientJson,
  walletId,
  picture,
  size,
}: {
  gradientJson: string;
  walletId: string;
  picture: string | null;
  size: number;
}) {
  return (
    <span
      aria-hidden="true"
      className={cx('inline-block shrink-0 rounded-full bg-sunken', picture && 'bg-cover bg-center')}
      style={{
        width: size,
        height: size,
        backgroundImage: picture ? `url("${picture}")` : walletAvatarBackground(gradientJson, walletId, size),
      }}
    />
  );
}

/** The picture the user chose for the wallet, or its generated avatar. */
export function WalletAvatar({ wallet, size }: { wallet: WalletMetadata; size: number }) {
  return <AvatarCircle gradientJson={wallet.gradientJson} walletId={wallet.id} picture={useWalletPicture(wallet)} size={size} />;
}

/** Asks to delete the wallet. Delete stays off until the balance shows. */
function DeleteWalletPanel({ wallet, onClose, onDeleted }: { wallet: WalletMetadata; onClose: () => void; onDeleted: () => void }) {
  const manager = useClient(WalletManagerService);
  const { fixedCoin } = useMoney();
  const queryClient = useQueryClient();
  const balance = useQuery({
    queryKey: ['settings', 'walletBalance', wallet.id],
    queryFn: async () => {
      const b = await manager.getBalance({ walletId: wallet.id });
      return b.confirmedSats + b.unconfirmedSats + b.immatureSats;
    },
  });
  let text = '';
  if (balance.error) {
    text = `Could not read the balance of ${wallet.name}: ${errorText(balance.error)}. Delete is off until the balance shows.`;
  } else if (balance.data !== undefined) {
    text = deleteWalletSubtitle(wallet.name, balance.data > 0 ? fixedCoin(balance.data) : null);
  }
  return (
    <ConfirmPanel
      title={`Delete ${wallet.name}?`}
      text={text}
      action="Delete Wallet"
      destructive
      enabled={balance.data !== undefined}
      onClose={onClose}
      onConfirm={async () => {
        try {
          await manager.deleteWallet({ walletId: wallet.id });
        } catch (err) {
          throw new Error(`Could not delete ${wallet.name}: ${errorText(err)}`);
        }
        await queryClient.invalidateQueries();
      }}
      onDone={onDeleted}
    />
  );
}

type NewPicture = { png: Uint8Array; url: string };

/** Edits the name and the picture of a wallet, and offers to delete it. */
function EditWalletStep({ wallet, wallets, onClose }: { wallet: WalletMetadata; wallets: WalletMetadata[]; onClose: () => void }) {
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
      await manager.updateWalletMetadata({
        walletId: wallet.id,
        name: next,
        gradientJson: wallet.gradientJson,
        picturePng: picture?.png,
        removePicture: picture === null && removePicture,
      });
    } catch (err) {
      setBusy(false);
      setError(`Could not save ${wallet.name}: ${errorText(err)}`);
      return;
    }
    await queryClient.invalidateQueries({ queryKey: keys.wallets });
    onClose();
  };
  if (placing) {
    return (
      <PlacePictureStep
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
    <Step
      title="Edit Wallet"
      onBack={onClose}
      busy={busy}
      error={error}
      buttons={<Button label="Save" loading={busy} onClick={name.trim() === '' ? null : () => void submit()} />}
      panel={deleting && <DeleteWalletPanel wallet={wallet} onClose={() => setDeleting(false)} onDeleted={onClose} />}
    >
      <AvatarCircle
        gradientJson={wallet.gradientJson}
        walletId={wallet.id}
        picture={picture?.url ?? (removePicture ? null : saved)}
        size={72}
      />
      <div className="h-4" />
      <Field label="Wallet Name" placeholder="Wallet name" autoFocus="select" value={name} onChange={setName} onSubmit={() => void submit()} />
      <div className="h-2" />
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
      <Row
        icon="iconPen"
        title="Change Picture"
        subtitle="Your own picture for this wallet"
        onClick={() => fileInput.current?.click()}
      />
      <Row
        icon="x"
        title="Remove Picture"
        trailing={null}
        onClick={
          showsPicture
            ? () => {
                setPicture(null);
                setRemovePicture(true);
              }
            : null
        }
      />
      <Row
        leading={<IconCircle icon="trash" className="text-negative" />}
        title="Delete Wallet"
        titleClassName="text-negative"
        onClick={blocked === null ? () => setDeleting(true) : null}
      />
      {blocked && <p className="line-clamp-6 text-[14px] leading-[1.25]">{blocked}</p>}
    </Step>
  );
}

function backupFileName(now: Date): string {
  const pad = (n: number) => `${n}`.padStart(2, '0');
  const date = `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`;
  const time = `${pad(now.getHours())}-${pad(now.getMinutes())}-${pad(now.getSeconds())}`;
  return `bitwindow-backup-${date}_${time}.zip`;
}

/**
 * Makes a ZIP of all wallet files and multisig data. A desktop browser with a folder picker writes it to the folder
 * the user picks; a phone or another browser downloads it.
 */
export function BackupPage() {
  const page = useSettingsPage();
  const wallet = useBitwindowdClient(WalletService);
  const phone = usePhone();
  const pick = phone ? null : folderPicker();
  const [folder, setFolder] = useState<SaveFolder | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState<string | null>(null);
  const choose = async (open: () => Promise<SaveFolder | null>) => {
    try {
      const picked = await open();
      if (picked) {
        setFolder(picked);
        setError(null);
      }
    } catch (err) {
      setError(`Failed to open file picker: ${errorText(err)}`);
    }
  };
  const create = async () => {
    setBusy(true);
    setError(null);
    const name = backupFileName(new Date());
    try {
      const data = (await wallet.createBackup({})).backupData;
      if (folder) {
        await saveInFolder(folder, name, data);
      } else {
        const url = URL.createObjectURL(new Blob([data as BlobPart], { type: 'application/zip' }));
        const link = document.createElement('a');
        link.href = url;
        link.download = name;
        link.click();
        URL.revokeObjectURL(url);
      }
    } catch (err) {
      setBusy(false);
      setError(`Backup failed: ${errorText(err)}`);
      return;
    }
    setBusy(false);
    setSaved(folder ? `${folder.name}/${name}` : name);
  };
  if (saved) {
    return (
      <Step
        title="Backup Complete!"
        done
        text="Your wallet has been backed up successfully."
        buttons={<Button label="Complete" onClick={page.close} />}
      >
        <p className="line-clamp-6 text-[14px] leading-[1.25] break-words">{saved}</p>
      </Step>
    );
  }
  return (
    <Step
      title="Backup Your Wallet"
      text="Create a secure backup of your wallet."
      onBack={page.close}
      busy={busy}
      error={error}
      buttons={
        <Button label="Create Backup" loading={busy} onClick={pick && !folder ? null : () => void create()} />
      }
    >
      <GroupTitle>What Will Be Backed Up</GroupTitle>
      <BulletLines
        lines={[
          'Master wallet and all derived keys',
          'All sidechain wallet seeds',
          'Multisig group configurations',
          'Transaction history and notes',
        ]}
      />
      {pick && (
        <>
          <div className="h-3" />
          <Row
            icon="folderOpen"
            title="Save Location"
            subtitle={folder ? folder.name : 'Select a folder'}
            onClick={() => void choose(pick)}
          />
        </>
      )}
    </Step>
  );
}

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

function WalletRow({ wallet, active, onClick }: { wallet: WalletMetadata; active: boolean; onClick: (() => void) | null }) {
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
  const router = useAppRouter();
  const page = useSettingsPage();
  const ask = useSettingsAsk();
  const lock = useLockWallet();
  const wallets = useWallets();
  const status = useWalletStatus();
  const list = wallets.data?.wallets ?? [];
  const known = status.data !== undefined && status.data.state !== WalletState.UNSPECIFIED;
  const encrypted = status.data?.encrypted === true;
  return (
    <div className="flex flex-col">
      <GroupTitle>Wallets</GroupTitle>
      <CardError error={wallets.error ? errorText(wallets.error) : null} />
      {list.map((w) => (
        <WalletRow
          key={w.id}
          wallet={w}
          active={w.id === wallets.data?.activeWalletId}
          onClick={walletActionInMode('edit') ? () => page.open(<EditWalletStep wallet={w} wallets={list} onClose={page.close} />) : null}
        />
      ))}
      {walletActionInMode('create') && <Row icon="plus" title="New Wallet" onClick={() => router.push(createWalletPath)} />}
      {walletActionInMode('generate') && <Row icon="key" title="Generate Wallet" onClick={() => router.push(generateWalletPath)} />}
      {walletActionInMode('importDescriptor') && (
        <Row icon="fileText" title="Import Descriptor" onClick={() => page.open(<ImportDescriptorStep onClose={page.close} />)} />
      )}
      {walletActionInMode('encryption') && <GroupTitle>Encryption</GroupTitle>}
      {!walletActionInMode('encryption') ? null : !known ? (
        <div className="flex justify-center p-5">
          <Spinner />
        </div>
      ) : !encrypted ? (
        <Row
          icon="lock"
          title="Encrypt Wallet"
          subtitle="Protect your wallet with a password"
          onClick={() => ask.ask(<EncryptWalletPanel onClose={ask.close} onBack={ask.close} />)}
        />
      ) : (
        <>
          <Row
            icon="iconPen"
            title="Change Password"
            onClick={() => ask.ask(<ChangePasswordPanel onClose={ask.close} onBack={ask.close} />)}
          />
          <Row icon="shield" title="Lock Wallet" onClick={() => void lock()} />
          <Row icon="x" title="Remove Encryption" onClick={() => page.open(<RemoveEncryptionStep onClose={page.close} />)} />
        </>
      )}
      {walletActionInMode('backup') && (
        <>
          <GroupTitle>Backup</GroupTitle>
          <Row icon="arrowDown" title="Create Backup" onClick={() => page.open(<BackupPage />)} />
          <Row icon="clockClockwise" title="Restore from Backup" onClick={() => page.open(<RestorePage />)} />
        </>
      )}
    </div>
  );
}
