'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { CheckCircleIcon, WarningCircleIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { useSettingsPage } from '@/components/settings';
import { Checkbox, SettingsGroup, SettingsRow, StepPage } from '@/components/settings-ui';
import { Button, cx, InlineError } from '@/components/ui';
import { WalletPasswordField, withWalletPassword } from '@/components/wallet-password';
import { DeletionType, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { NodeMode, WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useClient } from '@/lib/rpc';
import {
  type DeleteItem,
  firstBootMode,
  hasResetSelection,
  noReset,
  obliterates,
  type ResetChoice,
  resetButtonLabel,
  resetRequest,
  resetStatusText,
  resetTitle,
} from '@/lib/settings';
import { isWrongPassword } from '@/lib/wallet-setup';

function ItemMark({ item }: { item: DeleteItem }) {
  if (item.status === 'success') {
    return <CheckCircleIcon size={16} className="shrink-0 text-positive" />;
  }
  if (item.status === 'error') {
    return <WarningCircleIcon size={16} className="shrink-0 text-negative" />;
  }
  return <span className="inline-block h-[14px] w-[14px] shrink-0 rounded-full border border-ink-2" />;
}

/** Lists the files a reset touches, then deletes them. Wallet files move to wallet_backups/. */
export function ResetConfirmationPage({ choice }: { choice: ResetChoice }) {
  const page = useSettingsPage();
  const orchestrator = useClient(OrchestratorService);
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const request = resetRequest(choice);
  const gathered = useQuery({
    queryKey: ['settings', 'resetFiles', JSON.stringify(choice)],
    queryFn: async () =>
      (await orchestrator.gatherFilesToDelete({ items: request })).files.map(
        (f): DeleteItem => ({ path: f.path, isWallet: f.deletionType === DeletionType.WALLET, status: 'pending' }),
      ),
    staleTime: Infinity,
    gcTime: 0,
  });
  const [items, setItems] = useState<DeleteItem[] | null>(null);
  const [password, setPassword] = useState('');
  const [notice, setNotice] = useState<string | null>(null);
  const [deleting, setDeleting] = useState(false);
  const [sent, setSent] = useState(false);
  const [complete, setComplete] = useState(false);
  const [current, setCurrent] = useState(0);
  const shown = items ?? gathered.data ?? [];

  const finish = async (opts: { headers?: Record<string, string> }) => {
    if (choice.settings) {
      const mode = await wallet.getNodeMode({}, opts);
      if (mode.mode === NodeMode.UNSPECIFIED) {
        const status = await wallet.getWalletStatus({}, opts);
        await wallet.setNodeMode(
          { mode: firstBootMode(mode.lightModeAvailable, status.state !== WalletState.NO_WALLET) },
          opts,
        );
      }
    }
    await queryClient.invalidateQueries();
  };

  const start = async () => {
    const opts = withWalletPassword(password);
    setPassword('');
    setNotice(null);
    const list = (gathered.data ?? []).map((i) => ({ ...i }));
    const byPath = new Map(list.map((i, n) => [i.path, n]));
    setSent(true);
    const stream = orchestrator.deleteFiles({ items: request }, opts);
    let started = false;
    try {
      for await (const event of stream) {
        if (!started) {
          started = true;
          setDeleting(true);
        }
        const n = byPath.get(event.path);
        if (n !== undefined) {
          list[n] = { ...list[n], status: event.error === '' ? 'success' : 'error', error: event.error || undefined };
          setCurrent(n);
          setItems([...list]);
        }
      }
    } catch (err) {
      if (!started) {
        setSent(false);
        setNotice(isWrongPassword(err) ? 'Incorrect password' : errorText(err));
        return;
      }
      for (const [n, item] of list.entries()) {
        if (item.status === 'pending') {
          list[n] = { ...item, status: 'error', error: errorText(err) };
        }
      }
    }
    for (const [n, item] of list.entries()) {
      if (item.status === 'pending') {
        list[n] = { ...item, status: 'error', error: 'No result from orchestrator' };
      }
    }
    setDeleting(true);
    setItems([...list]);
    setComplete(true);
    try {
      await finish(opts);
    } catch (err) {
      setNotice(errorText(err));
    }
  };

  const back = page.close;

  if (gathered.isPending) {
    return (
      <StepPage state="ready" title="Confirm Deletion" subtitle="Gathering files..." onBack={page.close} buttons={null} />
    );
  }
  if (gathered.error) {
    return (
      <StepPage
        state="failed"
        title="Confirm Deletion"
        subtitle={`Could not compute reset preview: ${errorText(gathered.error)}`}
        onBack={page.close}
        buttons={null}
      />
    );
  }
  if (shown.length === 0) {
    return <StepPage state="ready" title="Confirm Deletion" subtitle="Nothing to delete." onBack={page.close} buttons={null} />;
  }
  const errors = shown.filter((i) => i.status === 'error').length;
  return (
    <StepPage
      state={!complete ? 'warning' : errors === 0 ? 'done' : 'partial'}
      title={resetTitle(complete, errors)}
      subtitle={sent && !deleting ? 'Stopping binaries...' : resetStatusText(shown, deleting, complete, current)}
      onBack={back}
      backDisabled={sent && !complete}
      buttons={
        !deleting ? (
          <>
            <Button variant="secondary" disabled={sent} onClick={page.close}>
              Cancel
            </Button>
            <Button type="submit" form="reset-confirm" variant="danger" busy={sent}>
              {resetButtonLabel(shown)}
            </Button>
          </>
        ) : complete ? (
          <Button onClick={back}>Continue</Button>
        ) : null
      }
    >
      <div className="flex max-h-[50vh] w-full flex-col gap-1 overflow-y-auto rounded-small bg-surface p-3">
        {shown.map((item) => (
          <div key={item.path} className="flex items-start gap-2">
            {deleting && <ItemMark item={item} />}
            <span className={cx('min-w-0 font-mono text-[12px] break-all', item.status === 'error' ? 'text-negative' : 'text-ink-2')}>
              {item.path}
              {item.error && ` — ${item.error}`}
            </span>
          </div>
        ))}
      </div>
      {!deleting && (
        <form
          id="reset-confirm"
          className="w-full max-w-[400px]"
          onSubmit={(e) => {
            e.preventDefault();
            if (!sent) {
              void start();
            }
          }}
        >
          <WalletPasswordField id="reset-password" value={password} onChange={setPassword} readOnly={sent} />
        </form>
      )}
      <InlineError>{notice}</InlineError>
    </StepPage>
  );
}

const options: { key: keyof ResetChoice; label: string; description: string; destructive?: boolean }[] = [
  { key: 'software', label: 'Node software', description: 'Deletes all binaries, so they download again' },
  { key: 'data', label: 'Blockchain data', description: 'Syncs the blockchain again from scratch' },
  { key: 'logs', label: 'Log files', description: 'Removes all debug and server logs' },
  { key: 'settings', label: 'BitWindow settings', description: 'Sets all configuration back to the defaults' },
  { key: 'wallet', label: 'Wallet files', description: 'Back up your seed phrase first', destructive: true },
  { key: 'sidechains', label: 'Apply to sidechains too', description: 'Deletes the same data for every sidechain' },
];

export function SettingsReset() {
  const page = useSettingsPage();
  const [choice, setChoice] = useState<ResetChoice>(noReset);
  const all = obliterates(choice);
  const set = (key: keyof ResetChoice, value: boolean) => setChoice({ ...choice, [key]: value });
  const setAll = (value: boolean) =>
    setChoice({ software: value, data: value, logs: value, settings: value, wallet: value, sidechains: value });
  return (
    <div className="flex flex-col gap-4">
      <SettingsGroup title="What to delete" description="Pick the data to remove, then reset.">
        {options.map((o) => (
          <SettingsRow
            key={o.key}
            leading={<Checkbox label={o.label} checked={choice[o.key]} onChange={(v) => set(o.key, v)} />}
            label={o.label}
            description={o.description}
            destructive={o.destructive}
            onClick={() => set(o.key, !choice[o.key])}
          />
        ))}
      </SettingsGroup>
      <SettingsGroup>
        <SettingsRow
          leading={<Checkbox label="Obliterate everything" checked={all} onChange={setAll} />}
          label="Obliterate everything"
          description="Selects every option above, sidechains included"
          destructive
          onClick={() => setAll(!all)}
        />
      </SettingsGroup>
      <div className="border-t border-line pt-2">
        <Button
          variant="danger"
          disabled={!hasResetSelection(choice)}
          onClick={() => page.open(<ResetConfirmationPage choice={choice} />)}
        >
          Reset Selected
        </Button>
      </div>
    </div>
  );
}
