'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { PasswordField } from '@/components/modern/field';
import { BulletLines } from '@/components/modern/lines';
import { Button, CardError, ChoiceRow, Empty, GroupTitle, SkeletonRows } from '@/components/modern/parts';
import { ProgressStep } from '@/components/modern/progress-step';
import { Step } from '@/components/modern/step';
import { useMoney } from '@/components/news-parts';
import { useSettingsPage } from '@/components/settings';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { type WalletBackup, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import {
  applyStatus,
  backendPlan,
  backupFileTypes,
  backupLabel,
  backupLine,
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

type PickedBackup = { name: string; bytes: Uint8Array };

type PasswordAsk = { id: number; name: string; error: string | null; answer: (password: string | null) => void };

/** Asks for the password of an encrypted backup. */
function BackupPasswordStep({ ask }: { ask: PasswordAsk }) {
  const [password, setPassword] = useState('');
  const submit = () => {
    if (password !== '') {
      ask.answer(password);
    }
  };
  return (
    <Step
      title="Encrypted Wallet Backup"
      text={ask.name}
      onBack={() => ask.answer(null)}
      buttons={<Button label="Restore" onClick={password === '' ? null : submit} />}
    >
      <PasswordField
        value={password}
        onChange={setPassword}
        placeholder="Enter wallet password"
        autoComplete="current-password"
        autoFocus
        error={ask.error}
        onSubmit={submit}
      />
    </Step>
  );
}

function LocalBackups({ selected, onSelect }: { selected: WalletBackup | null; onSelect: (backup: WalletBackup) => void }) {
  const manager = useClient(WalletManagerService);
  const { coin } = useMoney();
  const backups = useQuery({ queryKey: localBackupsKey, queryFn: () => manager.listWalletBackups({}) });
  if (backups.isPending) {
    return <SkeletonRows label="Loading local wallet backups..." count={2} />;
  }
  if (backups.error) {
    return <CardError error={`Failed to load local wallet backups: ${errorText(backups.error)}`} />;
  }
  if (backups.data.backups.length === 0) {
    return <Empty>No local wallet backups found</Empty>;
  }
  return (
    <div role="listbox" aria-label="Local Wallet Backups" className="flex flex-col">
      {backups.data.backups.map((b) => (
        <ChoiceRow
          key={b.backupId}
          icon={b.encrypted ? 'lock' : 'wallet'}
          title={backupLabel(b)}
          subtitle={backupLine(b, coin)}
          selected={selected?.backupId === b.backupId}
          onClick={b.valid ? () => onSelect(b) : null}
        />
      ))}
    </div>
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
      <div role="listbox" aria-label="Backup File" className="flex flex-col">
        <ChoiceRow
          icon="fileArrowUp"
          title={file?.name ?? 'Select Backup File'}
          subtitle="From this device"
          selected={file !== null}
          onClick={() => input.current?.click()}
        />
      </div>
    </>
  );
}

/** Restores a local backup, or adds the wallets of a backup file. */
export function RestorePage() {
  const page = useSettingsPage();
  const bitwindowd = useBitwindowdClient(WalletService);
  const manager = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const [file, setFile] = useState<PickedBackup | null>(null);
  const [selected, setSelected] = useState<WalletBackup | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [restoring, setRestoring] = useState(false);
  const [done, setDone] = useState(false);
  const [added, setAdded] = useState(false);
  const [progress, setProgress] = useState<RestoreProgress>(emptyProgress);
  const [ask, setAsk] = useState<PasswordAsk | null>(null);
  const asks = useRef(0);

  const askPassword = (name: string, err: string | null) =>
    new Promise<string | null>((resolve) =>
      setAsk({
        id: ++asks.current,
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

  const restoreFile = async (picked: PickedBackup) => {
    let p = plannedSteps(['Validating Backup File', 'Adding the Wallets of the Backup', 'Restore Complete'], Date.now());
    const show = (next: RestoreProgress) => {
      p = next;
      setProgress(next);
    };
    show(nextStep(p, Date.now()));
    try {
      const validation = await bitwindowd.validateBackup({ backupData: picked.bytes, filename: picked.name });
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
      show(failStep(p, Date.now()));
      setError(errorText(err));
    }
  };

  const restoreLocal = async (backup: WalletBackup, passwordError: string | null = null) => {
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
      for await (const msg of manager.restoreWalletBackupStream({ backupId: backup.backupId, password: backupPassword })) {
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
        await restoreLocal(backup, wrongBackupPassword);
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
    setError(null);
    setDone(false);
    setAdded(false);
    if (selected) {
      void restoreLocal(selected);
      return;
    }
    if (file) {
      setRestoring(true);
      void restoreFile(file);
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

  if (ask) {
    return <BackupPasswordStep key={ask.id} ask={ask} />;
  }

  if (restoring || done) {
    const failed = !done && error !== null;
    return (
      <Step
        title="Restoring Wallet"
        text={
          failed
            ? undefined
            : done
              ? added
                ? 'Restored the backup. Your other wallets stay.'
                : 'Wallet restored successfully!'
              : 'Please wait while your wallet is restored...'
        }
        error={failed ? `Restore failed: ${error}` : null}
        buttons={done || failed ? <Button label="Close" secondary={!done} onClick={page.close} /> : undefined}
      >
        {progress.steps.map((s, i) => (
          <ProgressStep
            key={s.id}
            name={s.name}
            active={i === progress.current && s.ended === null}
            done={s.ended !== null && !s.failed}
            failed={s.failed}
            ms={s.ended !== null ? s.ended - s.started : null}
          />
        ))}
      </Step>
    );
  }

  return (
    <Step
      title="Restore from Backup"
      text="This will restore your master seed and all sidechain wallets."
      onBack={page.close}
      error={error}
      buttons={<Button label="Restore Selected Backup" onClick={file === null && selected === null ? null : start} />}
    >
      <GroupTitle>Local Wallet Backups</GroupTitle>
      <LocalBackups
        selected={selected}
        onSelect={(b) => {
          setSelected(b);
          setFile(null);
          setError(null);
        }}
      />
      <GroupTitle>Backup File</GroupTitle>
      <FilePick file={file} onFile={(f) => void pick(f)} />
      <div className="h-2" />
      <BulletLines
        lines={['.zip - Full backup (wallet, multisig, transactions)', '.json - Just wallet.json (master seed only)']}
      />
    </Step>
  );
}
