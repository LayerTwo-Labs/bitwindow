'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { Field, FieldPair } from '@/components/modern/field';
import { Panel } from '@/components/modern/page';
import { Button, CardError, FormError, Row, Toggle, ValueRow } from '@/components/modern/parts';
import { useSettingsAsk } from '@/components/settings';
import { Button as UiButton, DetailLine, FieldLabel, InlineError, TextInput } from '@/components/ui';
import { NodeMode, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { remoteEnforcerEditable, type SoftFork, softForkStatus, softForks } from '@/lib/overview';
import { keys, useBinaries, useNodeMode, useSync } from '@/lib/queries';
import { useClient } from '@/lib/rpc';

const remoteEnforcerKey = ['settings', 'remoteEnforcer'];

/** The remote enforcer endpoint, and a save of a new user URL. An empty URL goes back to the default. */
function useRemoteEnforcer(onSaved: () => void) {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const current = useQuery({ queryKey: remoteEnforcerKey, queryFn: () => wallet.getRemoteEnforcer({}) });
  const [url, setUrl] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const set = async (value: string) => {
    if (busy) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await wallet.setRemoteEnforcer({ url: value });
    } catch (err) {
      setBusy(false);
      setError(errorText(err));
      return;
    }
    setBusy(false);
    await queryClient.invalidateQueries({ queryKey: remoteEnforcerKey });
    await queryClient.invalidateQueries({ queryKey: keys.nodeMode });
    onSaved();
  };
  return {
    url,
    setUrl,
    busy,
    set,
    endpoint: current.data?.url,
    isOverride: current.data?.isOverride === true,
    error: error ?? (current.error ? errorText(current.error) : null),
  };
}

/** Shows the remote enforcer endpoint, and sets or clears the user URL. */
export function RemoteEnforcerDialog({ onClose }: { onClose: () => void }) {
  const r = useRemoteEnforcer(onClose);
  return (
    <Dialog title="Remote enforcer" onClose={onClose} onSubmit={() => void r.set(r.url)} closable={!r.busy} className="w-[480px]">
      <div className="rounded-control bg-chip px-3 py-[13px]">
        <DetailLine label="Endpoint" value={<span className="font-mono break-all">{r.endpoint ? r.endpoint : 'None'}</span>} />
      </div>
      <div>
        <FieldLabel htmlFor="remote-enforcer-url">New URL</FieldLabel>
        <TextInput
          id="remote-enforcer-url"
          placeholder="https://host:port"
          value={r.url}
          readOnly={r.busy}
          onChange={(e) => r.setUrl(e.target.value)}
        />
      </div>
      <InlineError>{r.error}</InlineError>
      <div className="flex justify-end gap-2">
        <UiButton variant="secondary" disabled={!r.isOverride || r.busy} onClick={() => void r.set('')}>
          Use default
        </UiButton>
        <UiButton type="submit" busy={r.busy}>
          Save
        </UiButton>
      </div>
    </Dialog>
  );
}

/** The remote enforcer endpoint in a panel, with a field for a new URL. */
export function RemoteEnforcerPanel({ onClose }: { onClose: () => void }) {
  const r = useRemoteEnforcer(onClose);
  return (
    <Panel
      title="Remote Enforcer"
      onClose={onClose}
      busy={r.busy}
      footer={
        <>
          <FormError error={r.error} />
          <FieldPair>
            <Button label="Use Default" secondary onClick={r.isOverride && !r.busy ? () => void r.set('') : null} />
            <Button label="Save" loading={r.busy} onClick={() => void r.set(r.url)} />
          </FieldPair>
        </>
      }
    >
      <ValueRow label="Endpoint" value={r.endpoint ? r.endpoint : 'None'} />
      <div className="h-2" />
      <Field label="New URL" placeholder="https://host:port" value={r.url} onChange={r.setUrl} onSubmit={() => void r.set(r.url)} />
    </Panel>
  );
}

/** The state of the enforcer of each soft fork, for the overview card and the settings cards. */
export function useSoftForkStatuses() {
  const nodeMode = useNodeMode();
  const binaries = useBinaries();
  const sync = useSync();
  const full = nodeMode.data?.mode === NodeMode.FULL;
  const node = { full, remoteEnforcerAvailable: nodeMode.data?.remoteEnforcerAvailable ?? false };
  const enforcer = binaries.data?.find((b) => b.name === 'enforcer');
  return {
    nodeMode,
    status: (fork: SoftFork) => softForkStatus(fork, node, enforcer, sync.data?.enforcer),
    editable: (fork: SoftFork) => nodeMode.data !== undefined && remoteEnforcerEditable(fork, full),
  };
}

function SoftForkSection({ fork, onDetail }: { fork: SoftFork; onDetail?: () => void }) {
  const { status } = useSoftForkStatuses();
  const s = status(fork);
  const editable = s.detail !== undefined && s.detail !== '' && onDetail !== undefined;
  return (
    <section aria-label={fork.name} className="flex flex-col">
      <div className="flex items-center gap-3 pt-3 pb-2">
        <div className="flex min-w-0 flex-1 flex-col">
          <span className="text-[16px] leading-[1.25] font-medium">{fork.name}</span>
          <span className="line-clamp-3 text-[14px] leading-[1.25] text-ink-2">{fork.bips}</span>
        </div>
        {!fork.comingSoon && (
          <span className="opacity-40">
            <Toggle on={fork.byDefault} />
          </span>
        )}
      </div>
      <p className="line-clamp-6 text-[14px] leading-[1.25]">{fork.summary}</p>
      <div className="h-1" />
      {fork.byDefault && <ValueRow label="Default" value="On" />}
      <ValueRow label="Rules" value={fork.rules.join(', ')} />
      <ValueRow
        label="Status"
        value={!s.detail || editable ? s.label : `${s.label} · ${s.detail}`}
        valueClassName={s.tone === 'error' ? 'text-negative' : undefined}
      />
      {editable && <Row title={s.detail} titleLines={4} onClick={onDetail} />}
      <ValueRow label="Enforcer" value={fork.binaryName} />
    </section>
  );
}

/** The soft forks the node enforces. */
export function SettingsSoftForks() {
  const { editable, nodeMode } = useSoftForkStatuses();
  const ask = useSettingsAsk();
  return (
    <div className="flex flex-col">
      <p className="text-[14px] leading-[1.25] text-ink-2">
        Each soft fork runs its own enforcer beside Bitcoin Core. Your node follows only blocks that every enforcer accepts.
      </p>
      <CardError error={nodeMode.error ? `Could not read the node mode: ${errorText(nodeMode.error)}` : null} />
      {softForks.map((fork) => (
        <SoftForkSection
          key={fork.name}
          fork={fork}
          onDetail={editable(fork) ? () => ask.ask(<RemoteEnforcerPanel onClose={ask.close} />) : undefined}
        />
      ))}
    </div>
  );
}
