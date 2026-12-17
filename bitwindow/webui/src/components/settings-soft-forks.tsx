'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { Badge, Toggle } from '@/components/settings-ui';
import { Button, Card, DetailLine, FieldLabel, InlineError, StatusCell, TextInput } from '@/components/ui';
import { WalletPasswordField, withWalletPassword } from '@/components/wallet-password';
import { NodeMode, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { remoteEnforcerEditable, type SoftFork, softForkStatus, softForks } from '@/lib/overview';
import { keys, useBinaries, useNodeMode, useSync } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { isWrongPassword } from '@/lib/wallet-setup';

const remoteEnforcerKey = ['settings', 'remoteEnforcer'];

/** Shows the remote enforcer endpoint, and sets or clears the user URL. */
export function RemoteEnforcerDialog({ onClose }: { onClose: () => void }) {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const current = useQuery({ queryKey: remoteEnforcerKey, queryFn: () => wallet.getRemoteEnforcer({}) });
  const [url, setUrl] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const set = async (value: string) => {
    if (busy) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await wallet.setRemoteEnforcer({ url: value }, withWalletPassword(password));
    } catch (err) {
      setBusy(false);
      if (isWrongPassword(err)) {
        setPassword('');
        setError('Incorrect password');
        return;
      }
      setError(errorText(err));
      return;
    }
    setBusy(false);
    await queryClient.invalidateQueries({ queryKey: remoteEnforcerKey });
    await queryClient.invalidateQueries({ queryKey: keys.nodeMode });
    onClose();
  };

  const endpoint = current.data?.url;
  return (
    <Dialog title="Remote enforcer" onClose={onClose} onSubmit={() => void set(url)} closable={!busy} className="w-[480px]">
      <div className="rounded-control bg-chip px-3 py-[13px]">
        <DetailLine label="Endpoint" value={<span className="font-mono break-all">{endpoint ? endpoint : 'None'}</span>} />
      </div>
      <div>
        <FieldLabel htmlFor="remote-enforcer-url">New URL</FieldLabel>
        <TextInput
          id="remote-enforcer-url"
          placeholder="https://host:port"
          value={url}
          readOnly={busy}
          onChange={(e) => setUrl(e.target.value)}
        />
      </div>
      <WalletPasswordField id="remote-enforcer-password" value={password} onChange={setPassword} readOnly={busy} />
      <InlineError>{error ?? (current.error ? errorText(current.error) : null)}</InlineError>
      <div className="flex justify-end gap-2">
        <Button variant="secondary" disabled={!current.data?.isOverride || busy} onClick={() => void set('')}>
          Use default
        </Button>
        <Button type="submit" busy={busy}>
          Save
        </Button>
      </div>
    </Dialog>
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

function SoftForkCard({ fork, onDetail }: { fork: SoftFork; onDetail?: () => void }) {
  const { status } = useSoftForkStatuses();
  const s = status(fork);
  return (
    <Card className="flex flex-col gap-3 p-4" >
      <div className="flex items-start gap-3">
        <div className="flex min-w-0 flex-1 flex-col gap-0.5">
          <div className="flex items-center gap-2">
            <span className="text-[14px] font-semibold">{fork.name}</span>
            {fork.byDefault && <Badge>Default</Badge>}
          </div>
          <span className="text-[12px] text-ink-2">{fork.bips}</span>
        </div>
        {fork.comingSoon ? (
          <Badge tone="warning">Coming soon</Badge>
        ) : (
          <Toggle label={fork.name} checked={fork.byDefault} disabled onChange={() => {}} />
        )}
      </div>
      <p className="text-[12px] text-ink-2">{fork.summary}</p>
      <div className="flex flex-wrap gap-1.5">
        {fork.rules.map((rule) => (
          <Badge key={rule}>{rule}</Badge>
        ))}
      </div>
      <div className="h-px bg-line" />
      <div className="flex items-start gap-2">
        <span className="w-[120px] shrink-0 text-[12px] text-ink-2">Status</span>
        <StatusCell tone={s.tone} label={s.label} detail={s.detail} onDetail={onDetail} />
      </div>
      <div className="flex items-center gap-2">
        <span className="w-[120px] shrink-0 text-[12px] text-ink-2">Enforcer</span>
        <span className="min-w-0 truncate text-[12px]">{fork.binaryName}</span>
      </div>
    </Card>
  );
}

/** The soft forks the node enforces, one card each. */
export function SettingsSoftForks() {
  const { editable, nodeMode } = useSoftForkStatuses();
  const [dialog, setDialog] = useState(false);
  return (
    <div className="flex flex-col">
      <h3 className="text-[13px] font-semibold">Soft forks</h3>
      <p className="mt-1 mb-3 text-[12px] text-ink-2">
        Each soft fork runs its own enforcer beside Bitcoin Core. Your node follows only blocks that every enforcer accepts.
      </p>
      {nodeMode.error && <InlineError>{`Could not read the node mode: ${errorText(nodeMode.error)}`}</InlineError>}
      <div className="grid grid-cols-1 gap-3 lg:grid-cols-2">
        {softForks.map((fork) => (
          <SoftForkCard key={fork.name} fork={fork} onDetail={editable(fork) ? () => setDialog(true) : undefined} />
        ))}
      </div>
      {dialog && <RemoteEnforcerDialog onClose={() => setDialog(false)} />}
    </div>
  );
}
