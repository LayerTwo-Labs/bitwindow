'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useEffect, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { ConfirmPanel } from '@/components/modern/ask';
import { Field, FieldButton, FieldPair, Fields, Select } from '@/components/modern/field';
import { Panel } from '@/components/modern/page';
import { CardError, FormError, Link, Button as ModernButton, Row, SwitchRow } from '@/components/modern/parts';
import { useSettingsAsk, useSettingsPage } from '@/components/settings';
import { DataDirFields } from '@/components/settings-node-mode';
import { SettingsGroup, StepPage } from '@/components/settings-ui';
import { Button, InlineError } from '@/components/ui';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { BitcoinConfService, type NetworkOption } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useAppRouter } from '@/lib/app-router';
import { confPath } from '@/lib/conf';
import { useWallets } from '@/lib/queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import {
  activeWalletIsElectrum,
  dataDirDescription,
  dataDirRestartReason,
  privateConfText,
  restartSubtitle,
  restartTitle,
  type StepState,
  showsDataDir,
  snapshotSource,
  snapshotStatusText,
  snapshotSubtitle,
  snapshotTitle,
  swapSubtitle,
  swapTitle,
} from '@/lib/settings';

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
export function NetworkSwapPage({ from: fromProp, to }: { from: string; to: NetworkOption }) {
  const [from] = useState(fromProp);
  const page = useSettingsPage();
  const conf = useClient(BitcoinConfService);
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const queryClient = useQueryClient();
  const [dataDir, setDataDir] = useState<string | null>(null);
  const [state, setState] = useState<StepState>('ready');
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const timing = useTiming();

  const swap = async () => {
    setNotice(null);
    try {
      const info = await conf.getBitcoinNetworkInfo({});
      if (info.hasPrivateConf) {
        setNotice(privateConfText);
        return;
      }
      if (dataDir === null) {
        const plan = await conf.prepareNetworkChange({ network: to.id });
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
      setNotice(errorText(err));
      return;
    }
    setState('running');
    timing.start();
    try {
      await bitwindowd.updateNetwork({ network: to.network, dataDir: dataDir?.trim() ?? '', networkId: to.id });
    } catch (err) {
      setError(errorText(err));
      setState('failed');
      return;
    }
    timing.end();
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
          <InlineError>{notice}</InlineError>
        </form>
      )}
    </StepPage>
  );
}

/** The network switch page for a catalog network id, such as a link from the More page opens. */
export function NetworkSwapFromQuery({ to }: { to: string }) {
  const conf = useClient(BitcoinConfService);
  const page = useSettingsPage();
  const networks = useQuery({ queryKey: settingsKeys.networks, queryFn: () => conf.listNetworks({}) });
  const list = networks.data?.networks ?? [];
  const from = list.find((n) => n.isCurrent);
  const target = list.find((n) => n.id === to);
  if (networks.error) {
    return <StepPage state="failed" title={swapTitle('failed')} subtitle={errorText(networks.error)} onBack={page.close} buttons={null} />;
  }
  if (!networks.data) {
    return null;
  }
  if (!from || !target) {
    return <StepPage state="failed" title={swapTitle('failed')} subtitle={`Unknown network: ${to}`} onBack={page.close} buttons={null} />;
  }
  return <NetworkSwapPage from={from.displayName} to={target} />;
}

/** Restarts Bitcoin Core and the enforcer, so a new data directory takes effect. */
export function L1RestartPage({ reason }: { reason: string }) {
  const page = useSettingsPage();
  const orchestrator = useClient(OrchestratorService);
  const [state, setState] = useState<StepState>('ready');
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const timing = useTiming();

  const start = async () => {
    setNotice(null);
    setState('running');
    timing.start();
    try {
      await orchestrator.restartL1({});
    } catch (err) {
      timing.end();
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
          <InlineError>{notice}</InlineError>
        </form>
      )}
    </StepPage>
  );
}

/** Asks for a new data directory path, then saves the path. */
function DataDirPanel({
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
      await conf.setBitcoinConfigDataDir({ dataDir: path.trim(), network });
    } catch (err) {
      setBusy(false);
      setError(`Error selecting directory: ${errorText(err)}`);
      return;
    }
    await queryClient.invalidateQueries({ queryKey: settingsKeys.dataDir });
    onSaved();
  };
  return (
    <Panel
      title="Change Data Directory"
      onClose={onClose}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <ModernButton label="Save" loading={busy} onClick={path.trim() === '' ? null : () => void submit()} />
        </>
      }
    >
      <p className="text-[16px] leading-[1.25]">The folder on the node where Bitcoin Core writes chain data. It must exist and be writable.</p>
      <div className="h-3" />
      <Field
        label="Data Directory"
        placeholder="/path/to/bitcoin-data"
        value={path}
        readOnly={busy}
        onChange={setPath}
        onSubmit={() => void submit()}
        autoFocus
      />
    </Panel>
  );
}

function DataDirRow() {
  const conf = useClient(BitcoinConfService);
  const page = useSettingsPage();
  const ask = useSettingsAsk();
  const queryClient = useQueryClient();
  const dir = useQuery({ queryKey: settingsKeys.dataDir, queryFn: () => conf.getBitcoinDataDir({}) });
  if (!dir.data) {
    return <CardError error={dir.error ? errorText(dir.error) : null} />;
  }
  const { network, dataDir, hasPrivateConf, pickedDir } = dir.data;
  if (!showsDataDir(network, dataDir)) {
    return null;
  }
  const change = () =>
    ask.ask(
      <DataDirPanel
        network={network}
        current={pickedDir}
        onClose={ask.close}
        onSaved={() => page.open(<L1RestartPage reason={dataDirRestartReason} />)}
      />,
    );
  const clear = () =>
    ask.ask(
      <ConfirmPanel
        title="Clear Data Directory"
        text="Bitcoin Core goes back to its default data directory."
        action="Clear"
        onClose={ask.close}
        onConfirm={async () => {
          await conf.setBitcoinConfigDataDir({ dataDir: '', network });
          await queryClient.invalidateQueries({ queryKey: settingsKeys.dataDir });
        }}
      />,
    );
  return (
    <div className="py-2">
      <Field
        label="Data Directory"
        value={dataDir || 'Default Directory'}
        onChange={() => {}}
        readOnly
        mono
        detail={dataDirDescription(hasPrivateConf)}
        trailing={
          hasPrivateConf ? undefined : (
            <span className="flex shrink-0 items-center gap-1">
              {dataDir !== '' && <FieldButton icon="x" label="Clear data directory" onClick={clear} />}
              <Link label="Change" onClick={change} />
            </span>
          )
        }
      />
    </div>
  );
}

/** The page that loads a UTXO snapshot into the running Bitcoin Core. */
export function SnapshotPage({ source }: { source: string }) {
  const page = useSettingsPage();
  const orchestrator = useClient(OrchestratorService);
  const queryClient = useQueryClient();
  const [state, setState] = useState<StepState>('ready');
  const [status, setStatus] = useState('');
  const [percent, setPercent] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const timing = useTiming();

  const start = async () => {
    setState('running');
    timing.start();
    try {
      for await (const update of orchestrator.applyUTXOSnapshot(snapshotSource(source))) {
        if (update.message !== '') {
          setStatus(update.message);
        }
        if (update.downloadPercent > 0) {
          setPercent(update.downloadPercent);
        }
      }
    } catch (err) {
      setError(errorText(err));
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
    <div className="py-2">
      <Select
        label="Network"
        detail="The network this node connects to"
        error={networks.error ? errorText(networks.error) : null}
        options={list.map((n) => ({ value: n.id, label: n.displayName }))}
        selected={current?.id ?? null}
        onChange={
          current
            ? (id) => {
                const to = list.find((n) => n.id === id);
                if (to && id !== current.id) {
                  page.open(<NetworkSwapPage from={current.displayName} to={to} />);
                }
              }
            : null
        }
      />
    </div>
  );
}

function CoreVariantRow() {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const ask = useSettingsAsk();
  const variants = useQuery({ queryKey: settingsKeys.variants, queryFn: () => wallet.listCoreVariants({}) });
  const list = variants.data?.variants ?? [];
  if (list.length === 0) {
    return null;
  }
  const confirm = (id: string) =>
    ask.ask(
      <ConfirmPanel
        title="Switch Bitcoin Core Variant?"
        text="Bitcoin Core will be stopped, the new build downloaded if needed, and then restarted."
        action="Switch"
        onClose={ask.close}
        onConfirm={async () => {
          await wallet.setCoreVariant({ id });
          await queryClient.invalidateQueries({ queryKey: settingsKeys.variants });
        }}
      />,
    );
  return (
    <div className="py-2">
      <Select
        label="Build"
        detail="Which Bitcoin Core build the orchestrator runs"
        options={list.map((v) => ({ value: v.id, label: v.installed ? v.displayName : `${v.displayName} (will download)` }))}
        selected={variants.data?.activeId ?? null}
        onChange={(id) => id !== variants.data?.activeId && confirm(id)}
      />
    </div>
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
  const load = () => {
    if (text.trim() === '') {
      setError('Enter a snapshot URL or choose a file first');
      return;
    }
    page.open(<SnapshotPage source={text.trim()} />);
  };
  return (
    <div className="py-2">
      <Fields>
        <Field
          label="UTXO Snapshot"
          detail={snapshotStatusText(status.data) ?? 'Load an assumeutxo snapshot to skip the historical download'}
          placeholder="https://example.com/utxo-957600.dat"
          value={text}
          error={error ?? (status.error ? errorText(status.error) : null)}
          onChange={(value) => {
            setText(value);
            setError(null);
          }}
          onSubmit={load}
        />
        <ModernButton label="Load" onClick={load} />
      </Fields>
    </div>
  );
}

function EsploraRow() {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const server = useQuery({ queryKey: settingsKeys.electrum, queryFn: () => wallet.getElectrumServer({}) });
  const [text, setText] = useState('');
  const [result, setResult] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const filled = useRef(false);
  useEffect(() => {
    if (!filled.current && server.data?.url) {
      filled.current = true;
      setText((t) => (t === '' ? (server.data?.url ?? '') : t));
    }
  }, [server.data]);
  const set = async (url: string) => {
    setBusy(true);
    try {
      const res = await wallet.setElectrumServer({ url });
      setResult(url === '' ? `Reset to default server (tip height ${res.tipHeight})` : `Connected to ${res.url} (tip height ${res.tipHeight})`);
      if (url === '') {
        setText(res.url);
      }
      setError(null);
    } catch (err) {
      setResult(null);
      setError(`Could not ${url === '' ? 'reset' : 'switch'} server (kept previous): ${errorText(err)}`);
    }
    setBusy(false);
    await queryClient.invalidateQueries({ queryKey: settingsKeys.electrum });
  };
  return (
    <div className="py-2">
      <Fields>
        <Field
          label="Esplora Server"
          detail={
            result ??
            (server.data?.isOverride
              ? 'Custom server. Reset to return to the network default.'
              : 'The endpoint this wallet reads from and broadcasts to')
          }
          placeholder={server.data?.defaultUrl || 'https://...'}
          value={text}
          disabled={busy}
          error={error ?? (server.error ? errorText(server.error) : null)}
          onChange={(value) => {
            setText(value);
            setError(null);
          }}
          onSubmit={() => void set(text.trim())}
        />
        <FieldPair>
          <ModernButton label="Apply" loading={busy} onClick={() => void set(text.trim())} />
          {server.data?.isOverride && <ModernButton label="Reset" secondary onClick={() => void set('')} />}
        </FieldPair>
      </Fields>
    </div>
  );
}

function TorRow() {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const tor = useQuery({ queryKey: settingsKeys.tor, queryFn: () => wallet.getTorConfig({}) });
  const [text, setText] = useState('');
  const [result, setResult] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const filled = useRef(false);
  useEffect(() => {
    if (!filled.current && tor.data) {
      filled.current = true;
      setText((t) => (t === '' ? tor.data?.proxy || tor.data?.defaultProxy || '' : t));
    }
  }, [tor.data]);
  const apply = async (enabled: boolean) => {
    setBusy(true);
    try {
      const res = await wallet.setTorConfig({ enabled, proxy: text.trim() });
      setResult(enabled ? `Routing through ${res.proxy} (tip height ${res.tipHeight})` : `Tor routing disabled (tip height ${res.tipHeight})`);
      setError(null);
    } catch (err) {
      setResult(null);
      setError(`Could not apply Tor config (kept previous): ${errorText(err)}`);
    }
    setBusy(false);
    await queryClient.invalidateQueries({ queryKey: settingsKeys.tor });
  };
  return (
    <div className="py-2">
      <Fields>
        <SwitchRow
          title="Tor Routing"
          subtitle={result ?? 'Hides your IP from the Esplora server and reaches .onion endpoints'}
          value={tor.data?.enabled ?? false}
          onChange={tor.data && !busy ? (on) => void apply(on) : null}
        />
        <Field
          label="Tor proxy"
          placeholder={tor.data?.defaultProxy || '127.0.0.1:9050'}
          value={text}
          disabled={busy}
          error={error ?? (tor.error ? errorText(tor.error) : null)}
          onChange={(value) => {
            setText(value);
            setError(null);
          }}
          onSubmit={() => void apply(true)}
        />
        <ModernButton label="Apply" loading={busy} onClick={() => void apply(true)} />
      </Fields>
    </div>
  );
}

function ConfRow({ label, description, file }: { label: string; description: string; file: string }) {
  const router = useAppRouter();
  return <Row title={label} subtitle={description} label={`Edit ${label}`} onClick={() => router.push(confPath(file))} />;
}

export function SettingsNetwork() {
  const wallets = useWallets();
  const electrum = activeWalletIsElectrum(wallets.data?.wallets ?? [], wallets.data?.activeWalletId);
  return (
    <>
      <SettingsGroup title="Bitcoin Network">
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
    </>
  );
}
