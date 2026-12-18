'use client';

import type { MessageInitShape } from '@bufbuild/protobuf';
import { type Timestamp, timestampDate } from '@bufbuild/protobuf/wkt';
import { useQueryClient } from '@tanstack/react-query';
import { useEffect, useState } from 'react';
import { type Column, DataTable } from '@/components/data-table';
import { errorText } from '@/components/l1-overview';
import {
  AreaChart,
  InfoButton,
  MiningStat,
  MiningStrip,
  PasswordActionDialog,
  TitledCard,
  ToggleGroup,
} from '@/components/mining-parts';
import { Toggle } from '@/components/settings-ui';
import { TargetPicker } from '@/components/target-picker';
import {
  Button,
  Card,
  copyText,
  DetailGroup,
  DetailLine,
  DotsMenu,
  FieldLabel,
  StatusChip,
  TextInput,
} from '@/components/ui';
import {
  type AcceptedShare,
  type ConnectedMiner,
  type FoundBlock,
  type GetHashrateHistoryResponse,
  type GetStratumStatusResponse,
  HashrateRange,
  type PoolBlock,
  StratumService,
  type TargetSchema,
  TargetKind,
  WorkMode,
} from '@/gen/stratum/v1/stratum_pb';
import { formatCoin } from '@/lib/format';
import {
  areaPaths,
  bestShareInfo,
  blocksFoundInfo,
  blockStatus,
  chartLabels,
  chartPoints,
  customKey,
  expectedSecondsToBlock,
  expectedTimeInfo,
  formatAgo,
  formatDifficulty,
  formatHashrate,
  compactDuration,
  hashrateInfo,
  hashrateRanges,
  parseMiningSettings,
  poolAddressInfo,
  poolIdOfKey,
  recentSharesInfo,
  registryUrlOfKey,
  samePoolUrl,
  soloKey,
  targetDescription,
  targetItems,
  targetKey,
  truncateMiddle,
  workModeLabel,
  workModes,
} from '@/lib/mining';
import {
  miningKeys,
  useHashrateHistory,
  useMiningPools,
  usePoolBlocks,
  usePoolWindow,
  useReceiveAddress,
  useStratumStatus,
  useStratumTargets,
} from '@/lib/mining-queries';
import { useNetwork } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import type { CallOptions } from '@/lib/regtest-miner';

type Action =
  | { kind: 'start' }
  | { kind: 'stop' }
  | { kind: 'target'; key: string; label: string }
  | { kind: 'custom' }
  | { kind: 'workMode'; miner: ConnectedMiner; mode: WorkMode }
  | { kind: 'settings' };

type CustomFields = { url: string; worker: string; password: string };

const ago = (t: Timestamp | undefined) => (t ? formatAgo(timestampDate(t), new Date()) : '—');

/** The Stratum server on eCash: the miners, their shares and blocks, and where the work goes. */
export function StratumMiningTab({ requestedPool }: { requestedPool: string | null }) {
  const stratum = useClient(StratumService);
  const queryClient = useQueryClient();
  const network = useNetwork();
  const status = useStratumStatus();
  const targets = useStratumTargets();
  const [window] = usePoolWindow();
  const shares = useMiningPools(window);
  const [range, setRange] = useState(HashrateRange.DAY);
  const s = status.data;
  const history = useHashrateHistory(range, s?.running === true);
  const poolBlocks = usePoolBlocks(s?.target?.kind);
  const address = useReceiveAddress();

  const [choice, setChoice] = useState<string | null>(requestedPool ? customKey : null);
  const [fields, setFields] = useState<CustomFields>({ url: requestedPool ?? '', worker: '', password: 'x' });
  const [filled, setFilled] = useState(false);
  const [action, setAction] = useState<Action | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const saved = s?.target;
  // The first status fills the form from a saved custom pool, else the worker from the wallet address.
  useEffect(() => {
    if (filled || !s) {
      return;
    }
    if (saved?.kind === TargetKind.CUSTOM) {
      setFields((f) => ({
        url: requestedPool ?? saved.url,
        worker: saved.worker,
        password: requestedPool ? f.password : '',
      }));
      setFilled(true);
      return;
    }
    if (address.data) {
      setFields((f) => (f.worker === '' ? { ...f, worker: `${address.data}.` } : f));
      setFilled(true);
    }
  }, [filled, s, saved, address.data, requestedPool]);

  const key = choice ?? targetKey(saved);
  const running = s?.running === true;
  const solo = key === soloKey;
  const pendingCustom =
    key === customKey &&
    (saved?.kind !== TargetKind.CUSTOM || (choice !== null && !samePoolUrl(saved.url, fields.url)));
  const connected = running && !pendingCustom;
  const items = targetItems(targets.data ?? [], shares.data?.pools ?? [], window);

  const refresh = () => queryClient.invalidateQueries({ queryKey: miningKeys.stratum });
  const customTarget = (): MessageInitShape<typeof TargetSchema> => ({
    kind: TargetKind.CUSTOM,
    url: fields.url.trim(),
    worker: fields.worker.trim(),
    password: fields.password,
  });
  // A web session never reads the saved password, so an unchanged saved pool keeps it.
  const customChanged = () =>
    saved?.kind !== TargetKind.CUSTOM ||
    saved.url !== fields.url.trim() ||
    saved.worker !== fields.worker.trim() ||
    fields.password !== '';

  const choose = (next: string) => {
    const url = registryUrlOfKey(next);
    if (url !== null) {
      setFields((f) => ({ ...f, url }));
      setChoice(customKey);
      return;
    }
    if (next === customKey) {
      setChoice(customKey);
      return;
    }
    if (next === targetKey(saved)) {
      setChoice(null);
      return;
    }
    setAction({ kind: 'target', key: next, label: items.find((i) => i.value === next)?.label ?? next });
  };

  const run = async (a: Action, options: CallOptions) => {
    switch (a.kind) {
      case 'start':
        if (key === customKey && customChanged()) {
          await stratum.setTarget({ target: customTarget() }, options);
        }
        await stratum.startStratum({ port: s?.settings?.port ?? 0 }, options);
        break;
      case 'stop':
        await stratum.stopStratum({}, options);
        break;
      case 'target': {
        const poolId = poolIdOfKey(a.key);
        await stratum.setTarget(
          { target: poolId === null ? { kind: TargetKind.SOLO } : { kind: TargetKind.POOL, poolId } },
          options,
        );
        setChoice(null);
        break;
      }
      case 'custom':
        await stratum.setTarget({ target: customTarget() }, options);
        setChoice(null);
        break;
      case 'workMode':
        await stratum.setWorkMode({ address: a.miner.address, mode: a.mode }, options);
        break;
      case 'settings':
        break;
    }
    await refresh();
  };

  const copy = (label: string, value: string) => {
    copyText(value).then(
      () => setNotice(`${label} copied to clipboard`),
      (err: unknown) => setNotice(errorText(err)),
    );
  };

  const serverError = status.error ? errorText(status.error) : s?.error ? s.error : null;

  return (
    <>
      <MiningStrip
        title="Stratum server"
        subtitle="Mining for ASIC miners on your network"
        error={serverError}
        stats={s && <StratumStats status={s} solo={solo} />}
        status={<StatusChip tone={running ? 'success' : 'neutral'} label={running ? 'Running' : 'Stopped'} />}
        actions={
          <>
            <Button disabled={!s} onClick={() => setAction({ kind: running ? 'stop' : 'start' })}>
              {running ? 'Stop' : 'Start'}
            </Button>
            <DotsMenu
              label="Mining menu"
              items={[{ label: 'Mining settings', onSelect: () => setAction({ kind: 'settings' }) }]}
            />
          </>
        }
      />
      <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
        <Card className="order-first flex w-full shrink-0 flex-col gap-3 self-start p-4 md:order-last md:w-[380px]">
          <div className="flex items-center gap-2">
            <h2 className="min-w-0 flex-1 truncate text-[16px] font-semibold">Mine to</h2>
            {connected && s && (
              <DotsMenu
                label="Mine to menu"
                items={[
                  ...(s.poolUrl
                    ? [{ label: 'Copy pool address', onSelect: () => copy('Pool address', s.poolUrl) }]
                    : []),
                  { label: 'Copy password', onSelect: () => copy('Password', 'x') },
                ]}
              />
            )}
          </div>
          <TargetPicker items={items} value={key} onChange={choose} />
          <p className="text-[13px] text-ink-2">{targetDescription(key)}</p>
          {!running ? (
            key === customKey ? (
              <CustomFieldsForm fields={fields} onChange={setFields} />
            ) : (
              <DetailGroup>
                <PayoutLine status={s} />
              </DetailGroup>
            )
          ) : !connected ? (
            <>
              <CustomFieldsForm fields={fields} onChange={setFields} />
              <Button onClick={() => setAction({ kind: 'custom' })}>Mine to this pool</Button>
            </>
          ) : (
            s && (
              <DetailGroup>
                <DetailLine
                  label={
                    <span className="flex items-center gap-1">
                      Pool address
                      <InfoButton title="Pool address" message={poolAddressInfo} />
                    </span>
                  }
                  value={s.poolUrl || '—'}
                />
                <DetailLine label="Worker" value="Any name" />
                <DetailLine label="Password" value="x" />
                {s.target?.kind === TargetKind.CUSTOM && <DetailLine label="Pool worker" value={s.target.worker} />}
                {key !== customKey && <PayoutLine status={s} />}
              </DetailGroup>
            )
          )}
          {notice && <p className="text-[12px] text-ink-2">{notice}</p>}
        </Card>
        <div className="flex min-w-0 flex-1 flex-col gap-3 md:overflow-y-auto">
          {running && (
            <TitledCard
              title="Hashrate"
              error={history.error ? `Could not read the hashrate chart: ${errorText(history.error)}` : null}
              headerEnd={
                <ToggleGroup label="Hashrate range" items={hashrateRanges} value={range} onChange={setRange} />
              }
            >
              <HashrateChart history={history.data} range={range} />
            </TitledCard>
          )}
          <TitledCard title="Miners">
            <MinersTable
              miners={s?.miners ?? []}
              onMode={(miner, mode) => setAction({ kind: 'workMode', miner, mode })}
            />
          </TitledCard>
          <TitledCard
            title="Recent shares"
            headerEnd={
              <span className="flex items-center gap-2 text-[12px] text-ink-2">
                <InfoButton title="Recent shares" message={recentSharesInfo} />
                {`last ${s?.recentShares.length ?? 0} · a block needs ${formatDifficulty(s?.networkDifficulty ?? 0)}`}
              </span>
            }
          >
            <SharesTable shares={s?.recentShares ?? []} />
          </TitledCard>
          {solo ? (
            <TitledCard title="Blocks found">
              <BlocksTable blocks={s?.blocksFound ?? []} unit={network.ticker.symbol} />
            </TitledCard>
          ) : (
            <TitledCard title="Blocks the pool found" subtitle={poolBlocks.data?.unavailable || undefined}>
              <PoolBlocksTable
                blocks={poolBlocks.data?.blocks ?? []}
                empty={poolBlocks.data?.unavailable || 'No block found'}
                unit={network.ticker.symbol}
              />
            </TitledCard>
          )}
        </div>
      </div>
      {action && action.kind !== 'settings' && (
        <PasswordActionDialog
          id="stratum-password"
          {...actionText(action)}
          onRun={(options) => run(action, options)}
          onClose={() => setAction(null)}
        />
      )}
      {action?.kind === 'settings' && s && (
        <MiningSettingsDialog status={s} onSaved={refresh} onClose={() => setAction(null)} />
      )}
    </>
  );
}

function actionText(a: Action): { title: string; subtitle?: string; action: string; failure?: string } {
  switch (a.kind) {
    case 'start':
      return { title: 'Start', action: 'Start', failure: 'Could not start the stratum server' };
    case 'stop':
      return { title: 'Stop', action: 'Stop', failure: 'Could not stop the stratum server' };
    case 'target':
      return { title: 'Mine to', subtitle: a.label, action: 'Save', failure: 'Could not change where the work goes' };
    case 'custom':
      return {
        title: 'Mine to this pool',
        action: 'Mine to this pool',
        failure: 'Could not change where the work goes',
      };
    case 'workMode':
      return {
        title: 'Work mode',
        subtitle: workModeLabel(a.mode),
        action: 'Save',
        failure: 'Could not set the work mode',
      };
    case 'settings':
      return { title: 'Mining settings', action: 'Save' };
  }
}

function PayoutLine({ status }: { status: GetStratumStatusResponse | undefined }) {
  return (
    <DetailLine label="Payout address" value={<span className="break-all">{status?.payoutAddress || '—'}</span>} />
  );
}

function CustomFieldsForm({ fields, onChange }: { fields: CustomFields; onChange: (fields: CustomFields) => void }) {
  const field = (id: string, label: string, name: keyof CustomFields, placeholder: string) => (
    <div>
      <FieldLabel htmlFor={id}>{label}</FieldLabel>
      <TextInput
        id={id}
        value={fields[name]}
        placeholder={placeholder}
        onChange={(e) => onChange({ ...fields, [name]: e.target.value })}
      />
    </div>
  );
  return (
    <div className="flex flex-col gap-3">
      {field('pool-url', 'Pool address', 'url', 'stratum+tcp://')}
      {field('pool-worker', 'Worker', 'worker', 'address.worker')}
      {field('pool-password', 'Password', 'password', 'x')}
    </div>
  );
}

function StratumStats({ status, solo }: { status: GetStratumStatusResponse; solo: boolean }) {
  const miners = status.miners.length;
  const expected = expectedSecondsToBlock(status.networkDifficulty, status.hashrate);
  return (
    <>
      <MiningStat
        label="Hashrate"
        value={formatHashrate(status.hashrate)}
        subtitle={`${miners} ${miners === 1 ? 'miner' : 'miners'}`}
        info={hashrateInfo(status.hashrate, status.networkHashrate, status.networkDifficulty)}
      />
      <MiningStat
        label="Best share"
        value={formatDifficulty(status.bestShare)}
        subtitle={`of ${formatDifficulty(status.networkDifficulty)} needed for a block`}
        info={bestShareInfo(status.bestShare, status.bestShareWon, status.networkDifficulty)}
      />
      {solo ? (
        <>
          <MiningStat
            label="Blocks found"
            value={`${status.blocksFound.length}`}
            subtitle="since the server started"
            info={blocksFoundInfo}
          />
          <MiningStat
            label="Expected time to a block"
            value={expected === null ? '—' : compactDuration(expected)}
            subtitle="at the current hashrate"
            info={expectedTimeInfo}
          />
        </>
      ) : (
        <>
          <MiningStat
            label="Accepted shares"
            value={`${status.acceptedShares}`}
            subtitle={`${status.rejectedShares} rejected`}
            info={recentSharesInfo}
          />
          <MiningStat
            label="Pool"
            value={status.poolConnected ? 'Connected' : 'Disconnected'}
            positive={status.poolConnected}
            subtitle={status.poolHost || undefined}
          />
        </>
      )}
    </>
  );
}

function HashrateChart({ history, range }: { history: GetHashrateHistoryResponse | undefined; range: HashrateRange }) {
  const points = chartPoints(history?.points ?? []);
  return (
    <div className="flex flex-col gap-2">
      <AreaChart
        paths={areaPaths(
          points.map((p) => p.value),
          600,
          160,
        )}
        labels={chartLabels(points, range)}
      />
      <p className="text-[12px] text-ink-2">{`peak ${formatHashrate(history?.peak ?? 0)}  ·  now ${formatHashrate(history?.current ?? 0)}`}</p>
    </div>
  );
}

function optional(present: number | undefined, format: (v: number) => string): string {
  return present === undefined ? '—' : format(present);
}

function MinersTable({
  miners,
  onMode,
}: {
  miners: ConnectedMiner[];
  onMode: (miner: ConnectedMiner, mode: WorkMode) => void;
}) {
  const columns: Column<ConnectedMiner>[] = [
    { key: 'worker', label: 'Worker', width: '140px', cell: (m) => m.worker },
    { key: 'address', label: 'Address', width: '130px', cell: (m) => <span className="font-mono">{m.address}</span> },
    { key: 'hashrate', label: 'Hashrate', width: '100px', cell: (m) => formatHashrate(m.hashrate) },
    { key: 'best', label: 'Best share', width: '90px', cell: (m) => formatDifficulty(m.bestShare) },
    {
      key: 'shares',
      label: 'Accepted / rejected',
      width: '140px',
      cell: (m) => `${m.acceptedShares} / ${m.rejectedShares}`,
    },
    {
      key: 'temp',
      label: 'Temperature',
      width: '100px',
      cell: (m) => optional(m.temperatureCelsius, (v) => `${v.toFixed(0)} °C`),
    },
    { key: 'fan', label: 'Fan', width: '60px', cell: (m) => optional(m.fanPercent, (v) => `${v.toFixed(0)}%`) },
    { key: 'power', label: 'Power', width: '70px', cell: (m) => optional(m.powerWatts, (v) => `${v.toFixed(0)} W`) },
    {
      key: 'mode',
      label: 'Work mode',
      width: '120px',
      cell: (m) =>
        m.workMode === WorkMode.UNSPECIFIED ? (
          '—'
        ) : (
          <select
            aria-label={`Work mode of ${m.worker}`}
            value={m.workMode}
            onChange={(e) => {
              const mode = Number(e.target.value) as WorkMode;
              if (mode !== m.workMode) {
                onMode(m, mode);
              }
            }}
            className="h-8 rounded-control bg-sunken px-2 text-[13px]"
          >
            {workModes.map(([mode, label]) => (
              <option key={mode} value={mode}>
                {label}
              </option>
            ))}
          </select>
        ),
    },
    { key: 'last', label: 'Last share', width: '110px', cell: (m) => ago(m.lastShareTime) },
  ];
  return (
    <DataTable
      label="Miners"
      columns={columns}
      rows={miners}
      rowId={(m) => `${m.address}/${m.worker}`}
      empty="No miner connected"
      className="max-h-[320px]"
    />
  );
}

type ShareRow = { share: AcceptedShare; index: number };

function SharesTable({ shares }: { shares: AcceptedShare[] }) {
  const columns: Column<ShareRow>[] = [
    { key: 'when', label: 'When', width: '110px', cell: (r) => ago(r.share.time) },
    { key: 'worker', label: 'Worker', width: '140px', cell: (r) => r.share.worker },
    { key: 'target', label: 'Target', width: '90px', cell: (r) => formatDifficulty(r.share.target) },
    { key: 'actual', label: 'Actual', width: '90px', cell: (r) => formatDifficulty(r.share.actual) },
    {
      key: 'hash',
      label: 'Share hash',
      width: '560px',
      cell: (r) => <span className="font-mono">{r.share.block ? `${r.share.hash} · block` : r.share.hash}</span>,
    },
  ];
  return (
    <DataTable
      label="Recent shares"
      columns={columns}
      rows={shares.map((share, index) => ({ share, index }))}
      rowId={(r) => `${r.share.hash}/${r.index}`}
      empty="No share yet"
      className="max-h-[320px]"
    />
  );
}

function BlocksTable({ blocks, unit }: { blocks: FoundBlock[]; unit: string }) {
  const columns: Column<FoundBlock>[] = [
    { key: 'height', label: 'Height', width: '80px', cell: (b) => `${b.height}` },
    {
      key: 'hash',
      label: 'Block hash',
      width: '160px',
      cell: (b) => (
        <span className="font-mono" title={b.hash}>
          {truncateMiddle(b.hash)}
        </span>
      ),
    },
    { key: 'reward', label: 'Reward', width: '160px', cell: (b) => formatCoin(b.rewardSats, unit) },
    { key: 'worker', label: 'Found by', width: '140px', cell: (b) => b.worker },
    { key: 'time', label: 'Time', width: '110px', cell: (b) => ago(b.foundTime) },
    {
      key: 'status',
      label: 'Status',
      width: '160px',
      cell: (b) => (b.confirmations === undefined ? '—' : blockStatus(b.confirmations)),
    },
  ];
  return (
    <DataTable
      label="Blocks found"
      columns={columns}
      rows={blocks}
      rowId={(b) => b.hash}
      empty="No block found"
      className="max-h-[320px]"
    />
  );
}

function PoolBlocksTable({ blocks, empty, unit }: { blocks: PoolBlock[]; empty: string; unit: string }) {
  const columns: Column<PoolBlock>[] = [
    { key: 'height', label: 'Height', width: '80px', cell: (b) => `${b.height}` },
    {
      key: 'hash',
      label: 'Block hash',
      width: '160px',
      cell: (b) => (
        <span className="font-mono" title={b.hash}>
          {truncateMiddle(b.hash)}
        </span>
      ),
    },
    { key: 'reward', label: 'Pool reward', width: '160px', cell: (b) => formatCoin(b.rewardSats, unit) },
    { key: 'finder', label: 'Found by', width: '140px', cell: (b) => (b.mine ? `${b.finder} (you)` : b.finder) },
    {
      key: 'payout',
      label: 'My payout',
      width: '160px',
      cell: (b) => (b.myPayoutSats === undefined ? '—' : formatCoin(b.myPayoutSats, unit)),
    },
    { key: 'time', label: 'Time', width: '110px', cell: (b) => ago(b.foundTime) },
    {
      key: 'status',
      label: 'Status',
      width: '160px',
      cell: (b) => (b.confirmations === undefined ? '—' : blockStatus(b.confirmations)),
    },
  ];
  return (
    <DataTable
      label="Blocks the pool found"
      columns={columns}
      rows={blocks}
      rowId={(b) => b.hash}
      empty={empty}
      className="max-h-[320px]"
    />
  );
}

/** The port, difficulty floor, hasher and keep-mining settings, saved with the wallet password. */
function MiningSettingsDialog({
  status,
  onSaved,
  onClose,
}: {
  status: GetStratumStatusResponse;
  onSaved: () => Promise<void>;
  onClose: () => void;
}) {
  const stratum = useClient(StratumService);
  const settings = status.settings;
  const [port, setPort] = useState(`${settings?.port ?? ''}`);
  const [threads, setThreads] = useState(`${settings?.cpuThreads ?? ''}`);
  const [minDifficulty, setMinDifficulty] = useState(
    settings && settings.minDifficulty > 0 ? `${Math.round(settings.minDifficulty)}` : '',
  );
  const [cpuMining, setCpuMining] = useState(settings?.cpuMining ?? false);
  const [keepMining, setKeepMining] = useState(settings?.keepMiningOnClose ?? false);
  const input = (id: string, label: string, value: string, set: (v: string) => void, placeholder: string) => (
    <div>
      <FieldLabel htmlFor={id}>{label}</FieldLabel>
      <TextInput
        id={id}
        inputMode="numeric"
        value={value}
        placeholder={placeholder}
        onChange={(e) => set(e.target.value)}
      />
    </div>
  );
  const row = (label: string, checked: boolean, set: (v: boolean) => void) => (
    <div className="flex items-center justify-between gap-3 text-[13px]">
      <span className="min-w-0">{label}</span>
      <Toggle label={label} checked={checked} onChange={set} />
    </div>
  );
  return (
    <PasswordActionDialog
      id="settings-password"
      title="Mining settings"
      action="Save"
      onRun={async (options) => {
        const parsed = parseMiningSettings({ port, threads, minDifficulty });
        if ('error' in parsed) {
          throw new Error(parsed.error);
        }
        await stratum.setMiningSettings(
          {
            port: parsed.port,
            cpuMining,
            cpuThreads: parsed.threads,
            keepMiningOnClose: keepMining,
            minDifficulty: parsed.minDifficulty,
          },
          options,
        );
        await onSaved();
      }}
      onClose={onClose}
    >
      {input('mining-port', 'Port', port, setPort, '3333')}
      {input('mining-min-difficulty', 'Minimum difficulty', minDifficulty, setMinDifficulty, '8192')}
      {row('Mine with this computer', cpuMining, setCpuMining)}
      {input('mining-threads', 'CPU threads', threads, setThreads, '4')}
      {row('Keep mining when bitwindow closes', keepMining, setKeepMining)}
    </PasswordActionDialog>
  );
}
