'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Icon } from '@/components/modern/icon';
import { Button } from '@/components/modern/parts';
import { PathTree } from '@/components/modern/path-tree';
import { Step } from '@/components/modern/step';
import { useSettingsPage } from '@/components/settings';
import { CheckRow, SettingsGroup } from '@/components/settings-ui';
import { cx } from '@/components/ui';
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

function ItemMark({ item }: { item: DeleteItem }) {
  if (item.status === 'success') {
    return <Icon name="circleCheck" size={16} className="shrink-0 text-positive" />;
  }
  if (item.status === 'error') {
    return <Icon name="circleAlert" size={16} className="shrink-0 text-negative" />;
  }
  return <Icon name="circle" size={16} className="shrink-0 text-ink-2" />;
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
        (f): DeleteItem => ({
          path: f.path,
          isDirectory: f.isDirectory,
          isWallet: f.deletionType === DeletionType.WALLET,
          status: 'pending',
        }),
      ),
    staleTime: Infinity,
    gcTime: 0,
  });
  const [items, setItems] = useState<DeleteItem[] | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [deleting, setDeleting] = useState(false);
  const [sent, setSent] = useState(false);
  const [complete, setComplete] = useState(false);
  const [current, setCurrent] = useState(0);
  const shown = items ?? gathered.data ?? [];

  const finish = async () => {
    if (choice.settings) {
      const mode = await wallet.getNodeMode({});
      if (mode.mode === NodeMode.UNSPECIFIED) {
        const status = await wallet.getWalletStatus({});
        await wallet.setNodeMode(
          { mode: firstBootMode(mode.lightModeAvailable, status.state !== WalletState.NO_WALLET) });
      }
    }
    await queryClient.invalidateQueries();
  };

  const start = async () => {
    setNotice(null);
    const list = (gathered.data ?? []).map((i) => ({ ...i }));
    const byPath = new Map(list.map((i, n) => [i.path, n]));
    setSent(true);
    const stream = orchestrator.deleteFiles({ items: request });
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
        setNotice(errorText(err));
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
      await finish();
    } catch (err) {
      setNotice(errorText(err));
    }
  };

  const ready = gathered.data !== undefined && shown.length > 0;
  const errors = shown.filter((i) => i.status === 'error').length;
  const running = sent && !complete;
  const text = gathered.isPending
    ? 'Gathering files...'
    : ready
      ? sent && !deleting
        ? 'Stopping binaries...'
        : resetStatusText(shown, deleting, complete, current)
      : gathered.error
        ? undefined
        : 'Nothing to delete.';
  return (
    <Step
      title={resetTitle(complete, errors)}
      text={text}
      done={complete && errors === 0}
      onBack={page.close}
      busy={running}
      error={gathered.error ? `Could not compute reset preview: ${errorText(gathered.error)}` : notice}
      buttons={
        !ready ? undefined : complete ? (
          <Button label="Continue" onClick={page.close} />
        ) : (
          <>
            <Button label={resetButtonLabel(shown)} destructive loading={sent} onClick={() => void start()} />
            <Button label="Cancel" secondary onClick={sent ? null : page.close} />
          </>
        )
      }
    >
      {ready && !deleting && <PathTree entries={shown} />}
      {ready && deleting && (
        <ul className="flex flex-col">
          {shown.map((item) => (
            <li key={item.path} className="flex items-start gap-2 py-0.5">
              <ItemMark item={item} />
              <span
                className={cx(
                  'min-w-0 font-mono text-[12px] leading-[1.35] break-all',
                  item.status === 'error' ? 'text-negative' : 'text-ink-2',
                )}
              >
                {item.path}
                {item.error && ` — ${item.error}`}
              </span>
            </li>
          ))}
        </ul>
      )}
    </Step>
  );
}

const options: { key: keyof ResetChoice; label: string; description: string; destructive?: boolean }[] = [
  { key: 'software', label: 'Node Software', description: 'Deletes all binaries, so they download again' },
  { key: 'data', label: 'Blockchain Data', description: 'Syncs the blockchain again from scratch' },
  { key: 'logs', label: 'Log Files', description: 'Removes all debug and server logs' },
  { key: 'settings', label: 'BitWindow Settings', description: 'Sets all configuration back to the defaults' },
  { key: 'wallet', label: 'Wallet Files', description: 'Back up your seed phrase first', destructive: true },
  { key: 'sidechains', label: 'Apply to Sidechains Too', description: 'Deletes the same data for every sidechain' },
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
      <div>
        <SettingsGroup title="What to Delete" description="Pick the data to remove, then reset.">
          {options.map((o) => (
            <CheckRow
              key={o.key}
              label={o.label}
              description={o.description}
              destructive={o.destructive}
              value={choice[o.key]}
              onChange={(v) => set(o.key, v)}
            />
          ))}
        </SettingsGroup>
        <SettingsGroup>
          <CheckRow
            label="Obliterate Everything"
            description="Selects every option above, sidechains included"
            destructive
            value={all}
            onChange={setAll}
          />
        </SettingsGroup>
      </div>
      <Button
        label="Reset Selected"
        destructive
        onClick={hasResetSelection(choice) ? () => page.open(<ResetConfirmationPage choice={choice} />) : null}
      />
    </div>
  );
}
