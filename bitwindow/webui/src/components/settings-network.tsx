'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { useEffect, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { useSettingsPage } from '@/components/settings';
import { DataDirFields } from '@/components/settings-node-mode';
import { Dialog } from '@/components/dialog';
import {
  PasswordConfirmDialog,
  Select,
  SettingsGroup,
  SettingsRow,
  SmallButton,
  StepPage,
  Toggle,
} from '@/components/settings-ui';
import { Button, DotsMenu, FieldLabel, InlineError, TextInput } from '@/components/ui';
import { WalletPasswordField, withWalletPassword } from '@/components/wallet-password';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { BitcoinConfService, type NetworkOption } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useWallets } from '@/lib/queries';
import { confPath } from '@/lib/conf';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import {
  activeWalletIsElectrum,
  dataDirDescription,
  dataDirRestartReason,
  privateConfText,
  restartSubtitle,
  restartTitle,
  showsDataDir,
  type StepState,
  snapshotSource,
  snapshotStatusText,
  snapshotSubtitle,
  snapshotTitle,
  swapSubtitle,
  swapTitle,
} from '@/lib/settings';
import { isWrongPassword } from '@/lib/wallet-setup';

const settingsKeys = {
  networks: ['settings', 'networks'],
  variants: ['settings', 'coreVariants'],
  snapshot: ['settings', 'snapshot'],
  electrum: ['settings', 'electrum'],
  tor: ['settings', 'tor'],
  dataDir: ['settings', 'dataDir'],
};

type Timing = { start: number; end: number | null };

function useTiming() {
  const [timing, setTiming] = useState<Timing | null>(null);
  return {
    timing,
    start: () => setTiming({ start: Date.now(), end: null }),
    end: () => setTiming((t) => (t ? { ...t, end: Date.now() } : t)),
    ms: timing?.end ? timing.end - timing.start : null,
  };
}

/** The page that switches the Bitcoin network. bitwindowd swaps bitcoind and reloads its data in place. */
export function NetworkSwapPage({ from, to }: { from: string; to: NetworkOption }) {
  const page = useSettingsPage();
  const conf = useClient(BitcoinConfService);
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const queryClient = useQueryClient();
  const [password, setPassword] = useState('');
  const [dataDir, setDataDir] = useState<string | null>(null);
  const [state, setState] = useState<StepState>('ready');
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const timing = useTiming();

  const swap = async () => {
    const opts = withWalletPassword(password);
    setNotice(null);
    try {
      const config = await conf.getBitcoinConfig({}, opts);
      if (config.hasPrivateConf) {
        setNotice(privateConfText);
        return;
      }
      if (dataDir === null) {
        const plan = await conf.prepareNetworkChange({ network: to.id }, opts);
        if (plan.noOp) {
          page.close();
          return;
        }
        if (plan.mustSelectDatadir) {
          setDataDir('');
          return;
        }
      }
    } catch (err) {
      setPassword('');
      setNotice(isWrongPassword(err) ? 'Incorrect password' : errorText(err));
      return;
    }
    setState('running');
    timing.start();
    try {
      await bitwindowd.updateNetwork({ network: to.network, dataDir: dataDir?.trim() ?? '', networkId: to.id }, opts);
    } catch (err) {
      setPassword('');
      setError(isWrongPassword(err) ? 'Incorrect password' : errorText(err));
      setState('failed');
      return;
    }
    timing.end();
    setPassword('');
    setState('done');
    await queryClient.invalidateQueries();
  };

  const buttons =
    state === 'ready' ? (
      <>
        <Button variant="secondary" onClick={page.close}>
          Cancel
        </Button>
        <Button
          type="submit"
          form="network-swap"
          disabled={dataDir !== null && dataDir.trim() === ''}
        >{`Switch to ${to.displayName}`}</Button>
      </>
    ) : state === 'done' ? (
      <Button onClick={page.close}>Continue</Button>
    ) : state === 'failed' ? (
      <Button variant="secondary" onClick={page.close}>
        Close
      </Button>
    ) : null;

  return (
    <StepPage
      state={state}
      title={swapTitle(state)}
      subtitle={swapSubtitle(state, from, to.displayName, error)}
      step={state === 'ready' ? undefined : { name: 'Switching network', active: state === 'running', done: state === 'done', ms: timing.ms }}
      onBack={page.close}
      backDisabled={state === 'running'}
      buttons={buttons}
    >
      {state === 'ready' && (
        <form
          id="network-swap"
          className="flex w-full max-w-[400px] flex-col gap-4"
          onSubmit={(e) => {
            e.preventDefault();
            void swap();
          }}
        >
          {dataDir !== null && <DataDirFields networkName={to.displayName} path={dataDir} onPath={setDataDir} busy={false} />}
          <WalletPasswordField id="swap-password" value={password} onChange={setPassword} autoFocus />
          <InlineError>{notice}</InlineError>
        </form>
      )}
    </StepPage>
  );
}

/** Restarts Bitcoin Core and the enforcer, so a new data directory takes effect. */
export function L1RestartPage({ reason }: { reason: string }) {
  const page = useSettingsPage();
  const orchestrator = useClient(OrchestratorService);
  const [password, setPassword] = useState('');
  const [state, setState] = useState<StepState>('ready');
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const timing = useTiming();

  const start = async () => {
    const opts = withWalletPassword(password);
    setPassword('');
    setNotice(null);
    setState('running');
    timing.start();
    try {
      await orchestrator.restartL1({}, opts);
    } catch (err) {
      timing.end();
      if (isWrongPassword(err)) {
        setState('ready');
        setNotice('Incorrect password');
        return;
      }
      setError(errorText(err));
      setState('failed');
      return;
    }
    timing.end();
    setState('done');
  };

  return (
    <StepPage
      state={state}
      title={restartTitle(state)}
      subtitle={restartSubtitle(state, reason, error)}
      step={
        state === 'ready'
          ? undefined
          : { name: 'Restarting Bitcoin Core and Enforcer', active: state === 'running', done: state === 'done', ms: timing.ms }
      }
      onBack={page.close}
      backDisabled={state === 'running'}
      buttons={
        state === 'ready' ? (
          <>
            <Button variant="secondary" onClick={page.close}>
              Cancel
            </Button>
            <Button type="submit" form="l1-restart">
              Restart Now
            </Button>
          </>
        ) : state === 'done' ? (
          <Button onClick={page.close}>Continue</Button>
        ) : state === 'failed' ? (
          <Button variant="secondary" onClick={page.close}>
            Close
          </Button>
        ) : null
      }
    >
      {state === 'ready' && (
        <form
          id="l1-restart"
          className="w-full max-w-[400px]"
          onSubmit={(e) => {
            e.preventDefault();
            void start();
          }}
        >
          <WalletPasswordField id="restart-password" value={password} onChange={setPassword} autoFocus />
          <InlineError>{notice}</InlineError>
        </form>
      )}
    </StepPage>
  );
}

/** Asks for a new data directory path and the wallet password, then saves the path. */
function DataDirDialog({
  network,
  current,
  onClose,
  onSaved,
}: {
  network: string;
  current: string;
  onClose: () => void;
  onSaved: () => void;
}) {
  const conf = useClient(BitcoinConfService);
  const queryClient = useQueryClient();
  const [path, setPath] = useState(current);
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const submit = async () => {
    if (busy || path.trim() === '') {
      return;
    }
    if (path.trim() === current) {
      onClose();
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await conf.setBitcoinConfigDataDir({ dataDir: path.trim(), network }, withWalletPassword(password));
    } catch (err) {
      setBusy(false);
      setPassword('');
      setError(isWrongPassword(err) ? 'Incorrect password' : `Error selecting directory: ${errorText(err)}`);
      return;
    }
    await queryClient.invalidateQueries({ queryKey: settingsKeys.dataDir });
    onSaved();
  };
  return (
    <Dialog title="Change data directory" onClose={onClose} onSubmit={() => void submit()} closable={!busy} className="w-[480px]">
      <p className="text-[13px] text-ink-2">The folder on the node where Bitcoin Core writes chain data. It must exist and be writable.</p>
      <div>
        <FieldLabel htmlFor="data-dir-path">Data directory</FieldLabel>
        <TextInput
          id="data-dir-path"
          placeholder="/path/to/bitcoin-data"
          value={path}
          readOnly={busy}
          onChange={(e) => setPath(e.target.value)}
        />
      </div>
      <WalletPasswordField id="data-dir-password" value={password} onChange={setPassword} readOnly={busy} />
      <InlineError>{error}</InlineError>
      <Button type="submit" busy={busy} disabled={path.trim() === ''} className="h-[52px] w-full rounded-full text-[16px]">
        Save
      </Button>
    </Dialog>
  );
}

function DataDirRow() {
  const conf = useClient(BitcoinConfService);
  const page = useSettingsPage();
  const queryClient = useQueryClient();
  const dir = useQuery({ queryKey: settingsKeys.dataDir, queryFn: () => conf.getBitcoinDataDir({}) });
  const [dialog, setDialog] = useState<'change' | 'clear' | null>(null);
  if (!dir.data) {
    return dir.error ? (
      <SettingsRow label="Data directory">
        <InlineError>{errorText(dir.error)}</InlineError>
      </SettingsRow>
    ) : null;
  }
  const { network, dataDir, hasPrivateConf, pickedDir } = dir.data;
  if (!showsDataDir(network, dataDir)) {
    return null;
  }
  return (
    <SettingsRow label="Data directory" description={dataDirDescription(hasPrivateConf)}>
      <div className="flex items-center gap-2">
        <TextInput
          aria-label="Data directory path"
          readOnly
          className="min-w-0 flex-1 font-mono text-ink-2"
          value={dataDir || 'Default directory'}
          title={dataDir || 'Default directory'}
        />
        {!hasPrivateConf && (
          <>
            <Button variant="secondary" className="h-10" onClick={() => setDialog('change')}>
              Change
            </Button>
            {dataDir !== '' && <DotsMenu label="Data directory actions" items={[{ label: 'Clear', onSelect: () => setDialog('clear') }]} />}
          </>
        )}
      </div>
      {dialog === 'change' && (
        <DataDirDialog
          network={network}
          current={pickedDir}
          onClose={() => setDialog(null)}
          onSaved={() => {
            setDialog(null);
            page.open(<L1RestartPage reason={dataDirRestartReason} />);
          }}
        />
      )}
      {dialog === 'clear' && (
        <PasswordConfirmDialog
          title="Clear data directory"
          text="Bitcoin Core goes back to its default data directory."
          action="Clear"
          onConfirm={async (opts) => {
            await conf.setBitcoinConfigDataDir({ dataDir: '', network }, opts);
            await queryClient.invalidateQueries({ queryKey: settingsKeys.dataDir });
          }}
          onClose={() => setDialog(null)}
        />
      )}
    </SettingsRow>
  );
}

/** The page that loads a UTXO snapshot into the running Bitcoin Core. */
export function SnapshotPage({ source }: { source: string }) {
  const page = useSettingsPage();
  const orchestrator = useClient(OrchestratorService);
  const queryClient = useQueryClient();
  const [password, setPassword] = useState('');
  const [state, setState] = useState<StepState>('ready');
  const [status, setStatus] = useState('');
  const [percent, setPercent] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const timing = useTiming();

  const start = async () => {
    const opts = withWalletPassword(password);
    setPassword('');
    setState('running');
    timing.start();
    try {
      for await (const update of orchestrator.applyUTXOSnapshot(snapshotSource(source), opts)) {
        if (update.message !== '') {
          setStatus(update.message);
        }
        if (update.downloadPercent > 0) {
          setPercent(update.downloadPercent);
        }
      }
    } catch (err) {
      setError(isWrongPassword(err) ? 'Incorrect password' : errorText(err));
      setState('failed');
      return;
    }
    timing.end();
    setState('done');
    await queryClient.invalidateQueries({ queryKey: settingsKeys.snapshot });
  };

  return (
    <StepPage
      state={state}
      title={snapshotTitle(state)}
      subtitle={snapshotSubtitle(state, status, error)}
      detail={source}
      step={
        state === 'ready'
          ? undefined
          : { name: 'Loading snapshot into Bitcoin Core', active: state === 'running', done: state === 'done', ms: timing.ms }
      }
      onBack={page.close}
      backDisabled={state === 'running'}
      buttons={
        state === 'ready' ? (
          <Button type="submit" form="snapshot-load">
            Load snapshot
          </Button>
        ) : state === 'running' ? null : (
          <Button onClick={page.close}>Close</Button>
        )
      }
    >
      {state === 'running' && percent > 0 && (
        <div className="h-1.5 w-full max-w-[400px] overflow-hidden rounded-full bg-sunken">
          <div className="h-full bg-accent" style={{ width: `${percent}%` }} />
        </div>
      )}
      {state === 'ready' && (
        <form
          id="snapshot-load"
          className="w-full max-w-[400px]"
          onSubmit={(e) => {
            e.preventDefault();
            void start();
          }}
        >
          <WalletPasswordField id="snapshot-password" value={password} onChange={setPassword} autoFocus />
        </form>
      )}
    </StepPage>
  );
}

function NetworkRow() {
  const conf = useClient(BitcoinConfService);
  const page = useSettingsPage();
  const networks = useQuery({ queryKey: settingsKeys.networks, queryFn: () => conf.listNetworks({}) });
  const list = networks.data?.networks ?? [];
  const current = list.find((n) => n.isCurrent);
  return (
    <SettingsRow
      label="Network"
      description="The network this node connects to"
      trailing={
        current ? (
          <Select
            label="Network"
            value={current.id}
            options={list.map((n) => ({ value: n.id, label: n.displayName }))}
            onChange={(id) => {
              const to = list.find((n) => n.id === id);
              if (to && id !== current.id) {
                page.open(<NetworkSwapPage from={current.displayName} to={to} />);
              }
            }}
          />
        ) : null
      }
    >
      {networks.error && <InlineError>{errorText(networks.error)}</InlineError>}
    </SettingsRow>
  );
}

function CoreVariantRow() {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const variants = useQuery({ queryKey: settingsKeys.variants, queryFn: () => wallet.listCoreVariants({}) });
  const [target, setTarget] = useState<string | null>(null);
  const list = variants.data?.variants ?? [];
  if (list.length === 0) {
    return null;
  }
  return (
    <SettingsRow
      label="Build"
      description="Which Bitcoin Core build the orchestrator runs"
      trailing={
        <Select
          label="Build"
          value={variants.data?.activeId ?? ''}
          options={list.map((v) => ({ value: v.id, label: v.installed ? v.displayName : `${v.displayName} (will download)` }))}
          onChange={(id) => id !== variants.data?.activeId && setTarget(id)}
        />
      }
    >
      {target && (
        <PasswordConfirmDialog
          title="Switch Bitcoin Core variant?"
          text="Bitcoin Core will be stopped, the new build downloaded if needed, and then restarted."
          action="Switch"
          onConfirm={async (opts) => {
            await wallet.setCoreVariant({ id: target }, opts);
            await queryClient.invalidateQueries({ queryKey: settingsKeys.variants });
          }}
          onClose={() => setTarget(null)}
        />
      )}
    </SettingsRow>
  );
}

function SnapshotRow() {
  const orchestrator = useClient(OrchestratorService);
  const page = useSettingsPage();
  const status = useQuery({ queryKey: settingsKeys.snapshot, queryFn: () => orchestrator.getSnapshotStatus({}) });
  const [text, setText] = useState('');
  const [error, setError] = useState<string | null>(null);
  const filled = useRef(false);
  useEffect(() => {
    if (!filled.current && status.data?.availableUrl) {
      filled.current = true;
      setText((t) => (t === '' ? (status.data?.availableUrl ?? '') : t));
    }
  }, [status.data]);
  return (
    <SettingsRow
      label="UTXO snapshot"
      description={snapshotStatusText(status.data) ?? 'Load an assumeutxo snapshot to skip the historical download'}
    >
      <div className="flex gap-2">
        <TextInput
          aria-label="UTXO snapshot"
          className="min-w-0 flex-1"
          placeholder="https://example.com/utxo-957600.dat"
          value={text}
          onChange={(e) => {
            setText(e.target.value);
            setError(null);
          }}
        />
        <Button
          className="h-10"
          onClick={() => {
            if (text.trim() === '') {
              setError('Enter a snapshot URL or choose a file first');
              return;
            }
            page.open(<SnapshotPage source={text.trim()} />);
          }}
        >
          Load
        </Button>
      </div>
      <InlineError>{error ?? (status.error ? errorText(status.error) : null)}</InlineError>
    </SettingsRow>
  );
}

function EsploraRow() {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const server = useQuery({ queryKey: settingsKeys.electrum, queryFn: () => wallet.getElectrumServer({}) });
  const [text, setText] = useState('');
  const [change, setChange] = useState<'apply' | 'reset' | null>(null);
  const [result, setResult] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const filled = useRef(false);
  useEffect(() => {
    if (!filled.current && server.data?.url) {
      filled.current = true;
      setText((t) => (t === '' ? (server.data?.url ?? '') : t));
    }
  }, [server.data]);
  const set = async (url: string, opts: { headers?: Record<string, string> }) => {
    try {
      const res = await wallet.setElectrumServer({ url }, opts);
      setResult(url === '' ? `Reset to default server (tip height ${res.tipHeight})` : `Connected to ${res.url} (tip height ${res.tipHeight})`);
      if (url === '') {
        setText(res.url);
      }
      setError(null);
    } catch (err) {
      if (isWrongPassword(err)) {
        throw err;
      }
      setResult(null);
      setError(`Could not ${url === '' ? 'reset' : 'switch'} server (kept previous): ${errorText(err)}`);
    }
    await queryClient.invalidateQueries({ queryKey: settingsKeys.electrum });
  };
  return (
    <SettingsRow
      label="Esplora server"
      description={
        server.data?.isOverride
          ? 'Custom server. Reset to return to the network default.'
          : 'The endpoint this wallet reads from and broadcasts to'
      }
    >
      <div className="flex gap-2">
        <TextInput
          aria-label="Esplora server"
          className="min-w-0 flex-1"
          placeholder={server.data?.defaultUrl || 'https://...'}
          value={text}
          onChange={(e) => {
            setText(e.target.value);
            setError(null);
          }}
        />
        <Button className="h-10" onClick={() => setChange('apply')}>
          Apply
        </Button>
        {server.data?.isOverride && (
          <Button variant="ghost" className="h-10" onClick={() => setChange('reset')}>
            Reset
          </Button>
        )}
      </div>
      {result && <div className="text-[12px] text-positive">{result}</div>}
      <InlineError>{error ?? (server.error ? errorText(server.error) : null)}</InlineError>
      {change && (
        <PasswordConfirmDialog
          title="Esplora server"
          action={change === 'apply' ? 'Apply' : 'Reset'}
          onConfirm={(opts) => set(change === 'apply' ? text.trim() : '', opts)}
          onClose={() => setChange(null)}
        />
      )}
    </SettingsRow>
  );
}

function TorRow() {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const tor = useQuery({ queryKey: settingsKeys.tor, queryFn: () => wallet.getTorConfig({}) });
  const [text, setText] = useState('');
  const [enable, setEnable] = useState<boolean | null>(null);
  const [result, setResult] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const filled = useRef(false);
  useEffect(() => {
    if (!filled.current && tor.data) {
      filled.current = true;
      setText((t) => (t === '' ? tor.data?.proxy || tor.data?.defaultProxy || '' : t));
    }
  }, [tor.data]);
  const apply = async (enabled: boolean, opts: { headers?: Record<string, string> }) => {
    try {
      const res = await wallet.setTorConfig({ enabled, proxy: text.trim() }, opts);
      setResult(enabled ? `Routing through ${res.proxy} (tip height ${res.tipHeight})` : `Tor routing disabled (tip height ${res.tipHeight})`);
      setError(null);
    } catch (err) {
      if (isWrongPassword(err)) {
        throw err;
      }
      setResult(null);
      setError(`Could not apply Tor config (kept previous): ${errorText(err)}`);
    }
    await queryClient.invalidateQueries({ queryKey: settingsKeys.tor });
  };
  return (
    <SettingsRow
      label="Tor routing"
      description="Hides your IP from the Esplora server and reaches .onion endpoints"
      trailing={<Toggle label="Tor routing" checked={tor.data?.enabled ?? false} disabled={!tor.data} onChange={setEnable} />}
    >
      <div className="flex gap-2">
        <TextInput
          aria-label="Tor proxy"
          className="min-w-0 flex-1"
          placeholder={tor.data?.defaultProxy || '127.0.0.1:9050'}
          value={text}
          onChange={(e) => {
            setText(e.target.value);
            setError(null);
          }}
        />
        <Button className="h-10" onClick={() => setEnable(true)}>
          Apply
        </Button>
      </div>
      {result && <div className="text-[12px] text-positive">{result}</div>}
      <InlineError>{error ?? (tor.error ? errorText(tor.error) : null)}</InlineError>
      {enable !== null && (
        <PasswordConfirmDialog
          title="Tor routing"
          action="Apply"
          onConfirm={(opts) => apply(enable, opts)}
          onClose={() => setEnable(null)}
        />
      )}
    </SettingsRow>
  );
}

function ConfRow({ label, description, file }: { label: string; description: string; file: string }) {
  const router = useRouter();
  return (
    <SettingsRow
      label={label}
      description={description}
      trailing={
        <SmallButton variant="secondary" aria-label={`Edit ${label}`} onClick={() => router.push(confPath(file))}>
          Edit
        </SmallButton>
      }
    />
  );
}

export function SettingsNetwork() {
  const wallets = useWallets();
  const electrum = activeWalletIsElectrum(wallets.data?.wallets ?? [], wallets.data?.activeWalletId);
  return (
    <div className="flex flex-col gap-4">
      <SettingsGroup title="Bitcoin network">
        <NetworkRow />
        <DataDirRow />
        <ConfRow label="bitcoin.conf" description="Edit the Bitcoin Core configuration file" file="bitcoin" />
        <ConfRow label="Enforcer conf" description="Edit the settings the enforcer starts with" file="enforcer" />
      </SettingsGroup>
      <SettingsGroup title="Bitcoin Core">
        <CoreVariantRow />
        <SnapshotRow />
      </SettingsGroup>
      {electrum && (
        <SettingsGroup title="Connection">
          <EsploraRow />
          <TorRow />
        </SettingsGroup>
      )}
    </div>
  );
}

