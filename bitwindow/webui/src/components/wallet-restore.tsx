'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useRef, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { FileArrowUpIcon, LockIcon, WalletIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { useMoney } from '@/components/news-parts';
import { useSettingsPage } from '@/components/settings';
import { StepPage, StepRow } from '@/components/settings-ui';
import { Button, FieldLabel, InlineError, TextInput, cx } from '@/components/ui';
import { WalletPasswordField, withWalletPassword } from '@/components/wallet-password';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { type WalletBackup, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useWalletStatus } from '@/lib/queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import {
  applyStatus,
  backendPlan,
  backupBalance,
  backupFileTypes,
  backupLabel,
  balanceBreakdown,
  emptyProgress,
  endStep,
  failStep,
  isWrongBackupPassword,
  localBackupsKey,
  nextStep,
  plannedSteps,
  type RestoreProgress,
  wrongBackupPassword,
} from '@/lib/wallet-restore';
import { isWrongPassword } from '@/lib/wallet-setup';

type PickedBackup = { name: string; bytes: Uint8Array };

type PasswordAsk = { name: string; error: string | null; answer: (password: string | null) => void };

type CallOptions = { headers?: Record<string, string> };

/** Asks for the password of an encrypted backup. */
function BackupPasswordDialog({ ask }: { ask: PasswordAsk }) {
  const [password, setPassword] = useState('');
  const submit = () => {
    if (password !== '') {
      ask.answer(password);
    }
  };
  return (
    <Dialog title="Encrypted wallet backup" onClose={() => ask.answer(null)} onSubmit={submit} className="w-[400px]">
      <p className="text-[13px] break-words text-ink-2">{ask.name}</p>
      <div>
        <FieldLabel htmlFor="backup-password">Password</FieldLabel>
        <TextInput
          id="backup-password"
          type="password"
          placeholder="Enter wallet password"
          autoFocus
          value={password}
          onChange={(e) => setPassword(e.target.value)}
        />
      </div>
      <InlineError>{ask.error}</InlineError>
      <div className="flex justify-end gap-2">
        <Button variant="ghost" onClick={() => ask.answer(null)}>
          Cancel
        </Button>
        <Button type="submit" disabled={password === ''}>
          Restore
        </Button>
      </div>
    </Dialog>
  );
}

function LocalBackups({
  selected,
  onSelect,
}: {
  selected: WalletBackup | null;
  onSelect: (backup: WalletBackup) => void;
}) {
  const manager = useClient(WalletManagerService);
  const { coin } = useMoney();
  const backups = useQuery({ queryKey: localBackupsKey, queryFn: () => manager.listWalletBackups({}) });
  const box = 'rounded-card border border-line p-4 text-[13px]';
  if (backups.isPending) {
    return <div className={cx(box, 'text-ink-2')}>Loading local wallet backups...</div>;
  }
  if (backups.error) {
    return <InlineError>Failed to load local wallet backups: {errorText(backups.error)}</InlineError>;
  }
  if (backups.data.backups.length === 0) {
    return <div className={cx(box, 'text-ink-2')}>No local wallet backups found</div>;
  }
  return (
    <ul className="flex flex-col gap-2">
      {backups.data.backups.map((b) => {
        const on = selected?.backupId === b.backupId;
        const Icon = b.encrypted ? LockIcon : WalletIcon;
        return (
          <li key={b.backupId}>
            <button
              type="button"
              aria-pressed={on}
              disabled={!b.valid}
              onClick={() => onSelect(b)}
              className={cx(
                'flex w-full min-w-0 flex-col gap-2 rounded-card border p-[14px] text-left',
                on ? 'border-accent bg-accent/8' : 'border-line bg-canvas enabled:hover:bg-surface',
              )}
            >
              <span className="flex w-full min-w-0 items-center gap-2.5">
                <Icon size={18} className={cx('shrink-0', on ? 'text-accent' : 'text-ink-2')} />
                <span className={cx('min-w-0 flex-1 truncate text-[13px] font-semibold', !b.valid && 'text-ink-2')}>
                  {backupLabel(b)}
                </span>
                <span className={cx('min-w-0 shrink truncate text-right font-mono text-[13px]', !b.valid && 'text-ink-2')}>
                  {backupBalance(b, coin)}
                </span>
              </span>
              <span className="w-full truncate text-[12px] text-ink-2">
                {b.valid ? balanceBreakdown(b, coin) : b.errorMessage}
              </span>
            </button>
          </li>
        );
      })}
    </ul>
  );
}

function FilePick({ file, onFile }: { file: PickedBackup | null; onFile: (file: File) => void }) {
  const input = useRef<HTMLInputElement>(null);
  return (
    <>
      <input
        ref={input}
        type="file"
        accept={backupFileTypes}
        className="hidden"
        tabIndex={-1}
        aria-hidden="true"
        onChange={(e) => {
          const picked = e.target.files?.[0];
          e.target.value = '';
          if (picked) {
            onFile(picked);
          }
        }}
      />
      <button
        type="button"
        onClick={() => input.current?.click()}
        className={cx(
          'flex w-full min-w-0 items-center gap-3 rounded-card border p-4 text-left text-[13px] text-ink-2 hover:bg-surface',
          file ? 'border-accent' : 'border-line',
        )}
      >
        <span className="min-w-0 flex-1 break-all">{file?.name ?? 'Click to choose backup file...'}</span>
        <FileArrowUpIcon size={20} className="shrink-0" />
      </button>
    </>
  );
}

/** Restores a local backup, or adds the wallets of a backup file. The web gate needs an encrypted wallet for both. */
export function RestorePage() {
  const page = useSettingsPage();
  const bitwindowd = useBitwindowdClient(WalletService);
  const manager = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const status = useWalletStatus();
  const [file, setFile] = useState<PickedBackup | null>(null);
  const [selected, setSelected] = useState<WalletBackup | null>(null);
  const [password, setPassword] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [restoring, setRestoring] = useState(false);
  const [done, setDone] = useState(false);
  const [added, setAdded] = useState(false);
  const [progress, setProgress] = useState<RestoreProgress>(emptyProgress);
  const [ask, setAsk] = useState<PasswordAsk | null>(null);

  const askPassword = (name: string, err: string | null) =>
    new Promise<string | null>((resolve) =>
      setAsk({
        name,
        error: err,
        answer: (answer) => {
          setAsk(null);
          resolve(answer);
        },
      }),
    );

  const backToOptions = (message: string | null) => {
    setRestoring(false);
    setProgress(emptyProgress);
    setError(message);
  };

  const finish = async (addedWallets: boolean) => {
    await queryClient.invalidateQueries();
    setAdded(addedWallets);
    setDone(true);
    setRestoring(false);
  };

  const restoreFile = async (picked: PickedBackup, options: CallOptions) => {
    let p = plannedSteps(['Validating backup file', 'Adding the wallets of the backup', 'Restore complete'], Date.now());
    const show = (next: RestoreProgress) => {
      p = next;
      setProgress(next);
    };
    show(nextStep(p, Date.now()));
    try {
      const validation = await bitwindowd.validateBackup({ backupData: picked.bytes, filename: picked.name }, options);
      if (!validation.valid) {
        throw new Error(validation.errorMessage || 'Invalid backup file');
      }
      let passwordError: string | null = null;
      let started = false;
      while (true) {
        let backupPassword = '';
        if (validation.encrypted) {
          const answer = await askPassword(picked.name, passwordError);
          if (answer === null) {
            backToOptions(null);
            return;
          }
          backupPassword = answer;
        }
        if (!started) {
          started = true;
          show(nextStep(p, Date.now()));
        }
        try {
          await bitwindowd.restoreBackup(
            { backupData: picked.bytes, filename: picked.name, password: backupPassword },
            options,
          );
          break;
        } catch (err) {
          if (!validation.encrypted || !isWrongBackupPassword(err)) {
            throw err;
          }
          passwordError = wrongBackupPassword;
        }
      }
      show(endStep(nextStep(p, Date.now()), Date.now()));
      await finish(true);
    } catch (err) {
      if (isWrongPassword(err)) {
        backToOptions('Incorrect password');
        return;
      }
      show(failStep(p, Date.now()));
      setError(errorText(err));
    }
  };

  const restoreLocal = async (backup: WalletBackup, options: CallOptions, passwordError: string | null = null) => {
    let backupPassword = '';
    if (backup.encrypted) {
      const answer = await askPassword(backupLabel(backup), passwordError);
      if (answer === null) {
        backToOptions(null);
        return;
      }
      backupPassword = answer;
    }
    setProgress(emptyProgress);
    setRestoring(true);
    let p = emptyProgress;
    let complete = false;
    try {
      for await (const msg of manager.restoreWalletBackupStream({ backupId: backup.backupId, password: backupPassword }, options)) {
        if (msg.steps.length > 0) {
          p = backendPlan(msg.steps, Date.now());
          setProgress(p);
        }
        if (msg.status) {
          const result = applyStatus(p, msg.status, Date.now());
          p = result.progress;
          setProgress(p);
          if (result.error) {
            setError(result.error);
          }
          complete = complete || result.complete;
        }
      }
    } catch (err) {
      if (backup.encrypted && isWrongBackupPassword(err)) {
        setProgress(emptyProgress);
        setError(null);
        await restoreLocal(backup, options, wrongBackupPassword);
        return;
      }
      if (isWrongPassword(err)) {
        backToOptions('Incorrect password');
        return;
      }
      setError(errorText(err));
      return;
    }
    if (complete) {
      await finish(false);
    }
  };

  const start = () => {
    const options = withWalletPassword(password);
    setPassword('');
    setError(null);
    setDone(false);
    setAdded(false);
    if (selected) {
      void restoreLocal(selected, options);
      return;
    }
    if (file) {
      setRestoring(true);
      void restoreFile(file, options);
    }
  };

  const pick = async (picked: File) => {
    setError(null);
    try {
      setFile({ name: picked.name, bytes: new Uint8Array(await picked.arrayBuffer()) });
      setSelected(null);
    } catch (err) {
      setError(`Failed to read the file: ${err instanceof Error ? err.message : String(err)}`);
    }
  };

  const passwordDialog = ask && <BackupPasswordDialog ask={ask} />;

  if (restoring || done) {
    const failed = !done && error !== null;
    return (
      <>
        <StepPage
          state={done ? 'done' : failed ? 'failed' : 'running'}
          title="Restoring Wallet"
          subtitle={
            done
              ? added
                ? 'Restored the backup. Your other wallets stay.'
                : 'Wallet restored successfully!'
              : 'Please wait while your wallet is restored...'
          }
          onBack={page.close}
          backDisabled={!done && !failed}
          buttons={
            (done || failed) && (
              <Button variant={done ? 'primary' : 'secondary'} onClick={page.close}>
                Close
              </Button>
            )
          }
        >
          {progress.steps.map((s, i) => (
            <StepRow
              key={s.id}
              name={s.name}
              active={i === progress.current && s.ended === null}
              done={s.ended !== null && !s.failed}
              failed={s.failed}
              ms={s.ended !== null ? s.ended - s.started : null}
            />
          ))}
          {failed && (
            <div className="w-full">
              <InlineError>Restore failed: {error}</InlineError>
            </div>
          )}
        </StepPage>
        {passwordDialog}
      </>
    );
  }

  const encrypted = status.data?.encrypted === true;
  return (
    <div className="flex min-h-0 flex-1 flex-col items-center overflow-y-auto">
      <form
        className="flex w-full max-w-[600px] flex-col gap-4 py-4"
        onSubmit={(e) => {
          e.preventDefault();
          start();
        }}
      >
        <div className="flex flex-col gap-2 text-center">
          <h1 className="text-[20px] font-semibold sm:text-[24px]">Restore from backup</h1>
          <p className="text-[13px] text-ink-2">
            Restore your wallet from a local backup or a backup file. This will restore your master seed and all
            sidechain wallets.
          </p>
        </div>
        <div className="flex flex-col gap-3 rounded-card bg-surface p-4">
          <div className="text-[13px] font-semibold">Backup restore</div>
          <ul className="flex list-disc flex-col gap-1.5 pl-5 text-[13px]">
            <li>.zip - Full backup (wallet, multisig, transactions)</li>
            <li>.json - Just wallet.json (master seed only)</li>
          </ul>
        </div>
        <div className="flex flex-col gap-2">
          <div className="text-[13px] font-semibold">Local wallet backups:</div>
          <LocalBackups
            selected={selected}
            onSelect={(b) => {
              setSelected(b);
              setFile(null);
              setError(null);
            }}
          />
        </div>
        <div className="flex flex-col gap-2">
          <div className="text-[13px] font-semibold">Select backup file:</div>
          <FilePick file={file} onFile={(f) => void pick(f)} />
        </div>
        {encrypted && <WalletPasswordField id="restore-password" value={password} onChange={setPassword} />}
        <InlineError>{error}</InlineError>
        <div className="flex justify-between gap-2">
          <Button variant="secondary" onClick={page.close}>
            ← Back
          </Button>
          <Button type="submit" disabled={file === null && selected === null}>
            Restore selected backup
          </Button>
        </div>
      </form>
      {passwordDialog}
    </div>
  );
}
