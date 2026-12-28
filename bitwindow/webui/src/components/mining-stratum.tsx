'use client';

import type { MessageInitShape } from '@bufbuild/protobuf';
import { type Timestamp, timestampDate } from '@bufbuild/protobuf/wkt';
import { useQueryClient } from '@tanstack/react-query';
import { useEffect, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { barGroups, Bars } from '@/components/modern/bars';
import { Field, Fields } from '@/components/modern/field';
import { Icon } from '@/components/modern/icon';
import { InfoRow } from '@/components/modern/info-row';
import { ListCard, type MenuItem, MenuButton, Panel, ToolPage } from '@/components/modern/page';
import {
  Amount,
  BigValue,
  Button,
  Card,
  CardError,
  ChoiceRow,
  Empty,
  FactRow,
  FormError,
  GroupTitle,
  RoundButton,
  Row,
  SumRow,
  SwitchRow,
  ValueRow,
} from '@/components/modern/parts';
import { copyText } from '@/components/ui';
import {
  type AcceptedShare,
  type ConnectedMiner,
  type FoundBlock,
  type GetStratumStatusResponse,
  HashrateRange,
  type PoolBlock,
  StratumService,
  TargetKind,
  type TargetSchema,
  WorkMode,
} from '@/gen/stratum/v1/stratum_pb';
import { formatCoin, formatTime, groupThousands } from '@/lib/format';
import {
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
  hashrateInfo,
  hashrateRanges,
  parseMiningSettings,
  poolAddressInfo,
  poolIdOfKey,
  recentSharesInfo,
  registryUrlOfKey,
  soloKey,
  type TargetItem,
  targetDescription,
  targetItems,
  targetKey,
  truncateMiddle,
  workModeLabel,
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
import { compactDuration } from '@/lib/network';
import { useNetwork } from '@/lib/queries';
import { useClient } from '@/lib/rpc';

const none = '—';

type CustomFields = { url: string; worker: string; password: string };

/** A block that a miner of the user or of the pool found, as its row and panel show it. */
type BlockView = {
  height: number;
  hash: string;
  sats: bigint;
  finder: string;
  /** Null for a block with no known payout to the user. */
  payout: bigint | null;
  ofPool: boolean;
  age: string;
  status: string;
};

/** A panel of the page. A panel that another panel opens goes back to it. */
type Shown =
  | { kind: 'info'; title: string; value: string; info: string }
  | { kind: 'miner'; address: string; worker: string }
  | { kind: 'share'; share: AcceptedShare }
  | { kind: 'block'; block: BlockView }
  | { kind: 'stratum' }
  | { kind: 'pools' }
  | { kind: 'custom' }
  | { kind: 'settings' };

/** The panels that a phone shows over the whole screen, with the panels that they open. */
const pagePanels: ReadonlySet<Shown['kind']> = new Set(['miner', 'stratum', 'pools', 'custom', 'settings']);

const ago = (t: Timestamp | undefined) => (t ? formatAgo(timestampDate(t), new Date()) : none);

function foundView(block: FoundBlock): BlockView {
  return {
    height: block.height,
    hash: block.hash,
    sats: block.rewardSats,
    finder: block.worker,
    payout: null,
    ofPool: false,
    age: ago(block.foundTime),
    status: block.confirmations === undefined ? none : blockStatus(block.confirmations),
  };
}

function poolView(block: PoolBlock): BlockView {
  return {
    height: block.height,
    hash: block.hash,
    sats: block.rewardSats,
    finder: block.mine ? `${block.finder} (you)` : block.finder,
    payout: block.myPayoutSats ?? null,
    ofPool: true,
    age: ago(block.foundTime),
    status: block.confirmations === undefined ? none : blockStatus(block.confirmations),
  };
}

/** The Mining page of eCash: the hashrate, the session, the miners and the stratum server. */
export function StratumMiningTab({ requestedPool }: { requestedPool: string | null }) {
  const stratum = useClient(StratumService);
  const queryClient = useQueryClient();
  const ticker = useNetwork().ticker;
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
  const [stack, setStack] = useState<Shown[]>(requestedPool ? [{ kind: 'custom' }] : []);
  const [serverError, setServerError] = useState<string | null>(null);
  const [minerError, setMinerError] = useState<string | null>(null);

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

  const serverKey = targetKey(saved);
  const currentKey = choice ?? serverKey;
  const running = s?.running === true;
  const solo = serverKey === soloKey;
  const connected = running && !(currentKey === customKey && saved?.kind !== TargetKind.CUSTOM);
  const items = targetItems(targets.data ?? [], shares.data?.pools ?? [], window);
  const error = serverError ?? (status.error ? errorText(status.error) : s?.error || null);

  const refresh = () => queryClient.invalidateQueries({ queryKey: miningKeys.stratum });
  const open = (next: Shown) => {
    if (stack.some((shown) => shown.kind === 'custom')) {
      dropDraft();
    }
    setStack([next]);
  };
  const step = (next: Shown) => setStack((now) => [...now, next]);
  const back = () => setStack((now) => now.slice(0, -1));
  const close = () => setStack([]);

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

  /** Runs action, and shows failure with the error under it. True when it worked. */
  const run = async (failure: string, setError: (e: string | null) => void, action: () => Promise<unknown>) => {
    setError(null);
    try {
      await action();
      await refresh();
      return true;
    } catch (err) {
      setError(`${failure}: ${errorText(err)}`);
      return false;
    }
  };
  const changeTarget = (action: () => Promise<unknown>) =>
    run('Could not change where the work goes', setServerError, action);

  const fillPool = (url: string) => {
    setFields((f) => ({ ...f, url }));
    setChoice(customKey);
  };
  const choose = async (key: string) => {
    const url = registryUrlOfKey(key);
    if (url !== null) {
      fillPool(url);
      step({ kind: 'custom' });
      return;
    }
    setChoice(key);
    if (key === customKey) {
      return;
    }
    const poolId = poolIdOfKey(key);
    await changeTarget(() =>
      stratum.setTarget({ target: poolId === null ? { kind: TargetKind.SOLO } : { kind: TargetKind.POOL, poolId } }),
    );
    setChoice(null);
  };
  /** Shows the target of the server again, with its saved pool in the form. */
  const dropDraft = () => {
    if (saved?.kind === TargetKind.CUSTOM) {
      setFields({ url: saved.url, worker: saved.worker, password: '' });
    }
    setChoice(null);
  };
  const leaveCustom = (leave: () => void) => () => {
    dropDraft();
    leave();
  };
  const switchToCustom = async () => {
    const done = await changeTarget(async () => {
      if (customChanged()) {
        await stratum.setTarget({ target: customTarget() });
      }
    });
    if (done) {
      setChoice(null);
    }
    return done;
  };
  const start = () =>
    void run('Could not start the stratum server', setServerError, async () => {
      if (currentKey === customKey && customChanged()) {
        await stratum.setTarget({ target: customTarget() });
      }
      await stratum.startStratum({ port: s?.settings?.port ?? 0 });
    });
  const stop = () => void run('Could not stop the stratum server', setServerError, () => stratum.stopStratum({}));
  const setWorkMode = (miner: ConnectedMiner, mode: WorkMode) =>
    void run('Could not set the work mode', setMinerError, () =>
      stratum.setWorkMode({ address: miner.address, mode }),
    );

  const stratumMenu: MenuItem[] = [
    ...(connected && s?.poolUrl ? [{ label: 'Copy Pool Address', onSelect: () => void copyText(s.poolUrl) }] : []),
    ...(connected ? [{ label: 'Copy Password', onSelect: () => void copyText('x') }] : []),
    { label: 'Mining Settings', onSelect: () => open({ kind: 'settings' }) },
  ];
  const filter: MenuItem[] = [
    ...hashrateRanges.map(([value, label]) => ({
      label: `Hashrate of ${label}`,
      checked: value === range,
      onSelect: () => setRange(value),
    })),
    { label: 'Mining Settings', onSelect: () => open({ kind: 'settings' }) },
  ];

  const body = (
    <StratumBody
      status={s}
      error={error}
      items={items}
      onSolo={() => void choose(soloKey)}
      onPools={() => step({ kind: 'pools' })}
      onCustom={() => {
        void choose(customKey);
        step({ kind: 'custom' });
      }}
    />
  );
  const stratumButton = running ? (
    <Button label="Stop" secondary onClick={stop} />
  ) : (
    <Button label="Start" onClick={s ? start : null} />
  );

  const top = stack.at(-1);
  const leave = stack.length > 1 ? back : close;
  const panelBack = stack.length > 1 ? back : undefined;
  const panel = (() => {
    switch (top?.kind) {
      case undefined:
        return undefined;
      case 'info':
        return (
          <Panel title={top.title} onClose={close} onBack={panelBack}>
            <BigValue value={top.value} />
            <p className="line-clamp-[12] text-[16px] leading-[1.25]">{top.info}</p>
          </Panel>
        );
      case 'miner':
        return (
          <MinerPanel
            miner={s?.miners.find((m) => m.address === top.address && m.worker === top.worker)}
            worker={top.worker}
            error={minerError}
            onWorkMode={setWorkMode}
            onClose={close}
          />
        );
      case 'share':
        return <SharePanel share={top.share} onClose={close} />;
      case 'block':
        return <BlockPanel block={top.block} unit={ticker.symbol} onClose={close} />;
      case 'stratum':
        return (
          <Panel title="Stratum Server" onClose={close} menu={stratumMenu} footer={stratumButton}>
            {body}
          </Panel>
        );
      case 'pools':
        return (
          <PoolChoicePanel
            items={items}
            selected={currentKey}
            onChoose={(key) => {
              leave();
              void choose(key);
            }}
            onClose={close}
            onBack={panelBack}
          />
        );
      case 'custom':
        return (
          <CustomPoolPanel
            fields={fields}
            onChange={setFields}
            error={serverError}
            onMine={async () => {
              if (await switchToCustom()) {
                leave();
              }
            }}
            onClose={leaveCustom(close)}
            onBack={panelBack && leaveCustom(panelBack)}
          />
        );
      case 'settings':
        return <MiningSettingsPanel status={s} onSaved={refresh} onClose={close} onBack={panelBack} />;
    }
  })();

  const miners = s?.miners ?? [];
  const hashrate = formatHashrate(s?.hashrate ?? 0);
  const peak = history.data?.peak ?? 0;
  const points = history.data?.points ?? [];
  const chart = chartPoints(points);
  const unavailable = poolBlocks.data?.unavailable ?? '';
  const pooled = poolBlocks.data?.blocks ?? [];

  return (
    <ToolPage
      title="Mining"
      filter={filter}
      panel={panel}
      phonePage={stack[0] !== undefined && pagePanels.has(stack[0].kind)}
      side={
        <Card
          title="Stratum Server"
          trailing={<MenuButton label="More Actions" items={stratumMenu} onCard />}
        >
          {body}
          <div className="pt-4">{stratumButton}</div>
        </Card>
      }
    >
      <div className="@min-[820px]:hidden">
        <Card>
          <Row
            icon="pickaxe"
            title="Stratum Server"
            subtitle={error}
            trailing={<Amount value={running ? 'Running' : 'Stopped'} />}
            chevron
            onClick={() => open({ kind: 'stratum' })}
          />
        </Card>
      </div>
      <Card
        title="Hashrate"
        trailing={
          <RoundButton
            icon="info"
            label="About the Hashrate"
            size={32}
            iconSize={16}
            onCard
            onClick={() =>
              open({
                kind: 'info',
                title: 'Hashrate',
                value: hashrate,
                info: hashrateInfo(s?.hashrate ?? 0, s?.networkHashrate ?? 0, s?.networkDifficulty ?? 0),
              })
            }
          />
        }
      >
        <BigValue
          value={hashrate}
          detail={[
            `${miners.length} ${miners.length === 1 ? 'miner' : 'miners'}`,
            ...(running && peak > 0 ? [`peak ${formatHashrate(peak)}`] : []),
          ].join(' · ')}
        />
        <CardError error={history.error ? `Could not read the hashrate chart: ${errorText(history.error)}` : null} />
        {running && chart.length > 0 && (
          <Bars
            bars={barGroups(chart).map((group) => {
              const value = group.reduce((sum, p) => sum + p.value, 0) / group.length;
              return { value, tip: `${formatTime(group[group.length - 1].time)} · ${formatHashrate(value)}` };
            })}
            labels={chartLabels(chart, range)}
          />
        )}
      </Card>
      <SessionCard status={s} solo={solo} onInfo={(title, value, info) => open({ kind: 'info', title, value, info })} />
      <ListCard title="Miners" error={minerError} empty="No miner connected">
        {miners.map((miner) => (
          <Row
            key={`${miner.address}/${miner.worker}`}
            icon="iconConnectionStatus"
            title={miner.worker}
            subtitle={
              miner.lastShareTime
                ? `Connected · ${formatTime(timestampDate(miner.lastShareTime))}`
                : 'Connected · No share yet'
            }
            trailing={<Amount value={formatHashrate(miner.hashrate)} detail={miner.address} />}
            chevron
            onClick={() => open({ kind: 'miner', address: miner.address, worker: miner.worker })}
          />
        ))}
      </ListCard>
      <ListCard title="Recent Shares" empty="No share yet">
        {(s?.recentShares ?? []).map((share, i) => (
          <Row
            key={`${share.hash}/${i}`}
            icon={share.block ? 'pickaxe' : 'check'}
            title={share.worker}
            subtitle={[ago(share.time), ...(share.block ? ['block'] : [])].join(' · ')}
            trailing={<Amount value={formatDifficulty(share.actual)} detail={`of ${formatDifficulty(share.target)}`} />}
            chevron
            onClick={() => open({ kind: 'share', share })}
          />
        ))}
      </ListCard>
      {solo ? (
        <ListCard title="Blocks Found" empty="No block found">
          {(s?.blocksFound ?? []).map((block) => (
            <BlockRow key={block.hash} block={foundView(block)} unit={ticker.symbol} onOpen={open} />
          ))}
        </ListCard>
      ) : (
        <ListCard
          title="Blocks the Pool Found"
          top={
            unavailable !== '' && pooled.length > 0 ? (
              <p className="line-clamp-3 text-[14px] leading-[1.25] text-ink-2">{unavailable}</p>
            ) : undefined
          }
          empty={unavailable || 'No block found'}
        >
          {pooled.map((block) => (
            <BlockRow key={block.hash} block={poolView(block)} unit={ticker.symbol} onOpen={open} />
          ))}
        </ListCard>
      )}
    </ToolPage>
  );
}

/** The best share, the blocks or the pool, and the shares since the server started. */
function SessionCard({
  status,
  solo,
  onInfo,
}: {
  status: GetStratumStatusResponse | undefined;
  solo: boolean;
  onInfo: (title: string, value: string, info: string) => void;
}) {
  const best = status?.bestShare ?? 0;
  const difficulty = status?.networkDifficulty ?? 0;
  const expected = expectedSecondsToBlock(difficulty, status?.hashrate ?? 0);
  const info = (label: string, value: string, text: string) => (
    <InfoRow label={label} value={value} onClick={() => onInfo(label, value, text)} />
  );
  return (
    <Card title="This Session">
      {info(
        'Best Share',
        `${formatDifficulty(best)} of ${formatDifficulty(difficulty)}`,
        bestShareInfo(best, status?.bestShareWon ?? false, difficulty),
      )}
      {solo ? (
        <>
          {info('Blocks Found', `${status?.blocksFound.length ?? 0}`, blocksFoundInfo)}
          {info('Expected Time to a Block', expected === null ? none : compactDuration(expected), expectedTimeInfo)}
        </>
      ) : (
        <SumRow
          label="Pool"
          value={[status?.poolConnected ? 'Connected' : 'Disconnected', ...(status?.poolHost ? [status.poolHost] : [])].join(
            ' · ',
          )}
        />
      )}
      {info('Accepted Shares', groupThousands(status?.acceptedShares ?? 0n), recentSharesInfo)}
      <SumRow label="Rejected Shares" value={groupThousands(status?.rejectedShares ?? 0n)} />
    </Card>
  );
}

function BlockRow({ block, unit, onOpen }: { block: BlockView; unit: string; onOpen: (shown: Shown) => void }) {
  return (
    <Row
      icon="layers"
      title={groupThousands(block.height)}
      subtitle={`${block.status} · ${block.age}`}
      trailing={<Amount value={formatCoin(block.sats, unit)} detail={block.finder} />}
      chevron
      onClick={() => onOpen({ kind: 'block', block })}
    />
  );
}

function BlockPanel({ block, unit, onClose }: { block: BlockView; unit: string; onClose: () => void }) {
  return (
    <Panel title={`Block ${groupThousands(block.height)}`} onClose={onClose}>
      <BigValue value={formatCoin(block.sats, unit)} detail={block.ofPool ? 'Pool Reward' : 'Reward'} />
      <ValueRow label="Block Hash" value={truncateMiddle(block.hash)} title={block.hash} onClick={() => void copyText(block.hash)} />
      <ValueRow label="Found By" value={block.finder} />
      {block.ofPool && <ValueRow label="My Payout" value={block.payout === null ? none : formatCoin(block.payout, unit)} />}
      <ValueRow label="Time" value={block.age} />
      <ValueRow label="Status" value={block.status} />
    </Panel>
  );
}

function SharePanel({ share, onClose }: { share: AcceptedShare; onClose: () => void }) {
  return (
    <Panel title="Share" onClose={onClose}>
      <BigValue value={formatDifficulty(share.actual)} detail={share.block ? 'Block Found' : share.worker} />
      <ValueRow label="Target" value={formatDifficulty(share.target)} />
      <ValueRow label="Time" value={share.time ? formatTime(timestampDate(share.time)) : none} />
      {share.block && <ValueRow label="Worker" value={share.worker} />}
      <ValueRow label="Share Hash" value={truncateMiddle(share.hash)} title={share.hash} onClick={() => void copyText(share.hash)} />
    </Panel>
  );
}

const modeIcons = { [WorkMode.LOW]: 'arrowDown', [WorkMode.MID]: 'minus', [WorkMode.HIGH]: 'arrowUp' } as const;
const modes = [WorkMode.LOW, WorkMode.MID, WorkMode.HIGH] as const;

/** One miner: its numbers and its work mode. */
function MinerPanel({
  miner,
  worker,
  error,
  onWorkMode,
  onClose,
}: {
  /** Undefined for a miner that is not connected now. */
  miner: ConnectedMiner | undefined;
  worker: string;
  error: string | null;
  onWorkMode: (miner: ConnectedMiner, mode: WorkMode) => void;
  onClose: () => void;
}) {
  if (!miner) {
    return (
      <Panel title={worker} onClose={onClose}>
        <Empty>This miner is not connected</Empty>
      </Panel>
    );
  }
  const optional = (value: number | undefined, format: (v: number) => string) => (value === undefined ? none : format(value));
  return (
    <Panel title={miner.worker} onClose={onClose}>
      <BigValue
        value={formatHashrate(miner.hashrate)}
        detail={miner.lastShareTime ? `Last share ${formatAgo(timestampDate(miner.lastShareTime), new Date())}` : 'No share yet'}
      />
      <ValueRow label="Address" value={miner.address} onClick={() => void copyText(miner.address)} />
      <ValueRow label="Best Share" value={formatDifficulty(miner.bestShare)} />
      <ValueRow
        label="Accepted / Rejected"
        value={`${groupThousands(miner.acceptedShares)} / ${groupThousands(miner.rejectedShares)}`}
      />
      <ValueRow label="Temperature" value={optional(miner.temperatureCelsius, (v) => `${v.toFixed(0)} °C`)} />
      <ValueRow label="Fan" value={optional(miner.fanPercent, (v) => `${v.toFixed(0)}%`)} />
      <ValueRow label="Power" value={optional(miner.powerWatts, (v) => `${groupThousands(Math.round(v))} W`)} />
      {miner.workMode !== WorkMode.UNSPECIFIED && (
        <>
          <GroupTitle>Work Mode</GroupTitle>
          <FormError error={error} />
          {modes.map((mode) => (
            <ChoiceRow
              key={mode}
              icon={modeIcons[mode]}
              title={workModeLabel(mode)}
              selected={mode === miner.workMode}
              onClick={() => mode !== miner.workMode && onWorkMode(miner, mode)}
            />
          ))}
        </>
      )}
    </Panel>
  );
}

/** The check and the chevron of a row that is selected and opens a panel. */
function Selected() {
  return <Icon name="check" size={16} className="shrink-0" />;
}

/** The state of the server, the target of its work, and how a miner connects. */
function StratumBody({
  status,
  error,
  items,
  onSolo,
  onPools,
  onCustom,
}: {
  status: GetStratumStatusResponse | undefined;
  error: string | null;
  items: TargetItem[];
  onSolo: () => void;
  onPools: () => void;
  onCustom: () => void;
}) {
  const running = status?.running === true;
  const target = status?.target;
  const key = targetKey(target);
  const pools = items.filter((item) => item.section === 'Pools');
  const pool = pools.find((item) => item.value === key);
  const custom = key === customKey;
  const payout = status?.payoutAddress ?? '';
  const poolUrl = status?.poolUrl ?? '';
  return (
    <div className="flex flex-col">
      <FormError error={error} />
      <FactRow
        icon={running ? 'check' : 'stop'}
        title={running ? 'Running' : 'Stopped'}
        subtitle="For ASIC miners on your network"
      />
      <GroupTitle>Mine To</GroupTitle>
      <ChoiceRow icon="layers" title="Solo, Your Node" subtitle="No fee" selected={key === soloKey} onClick={onSolo} />
      {pools.length > 0 && (
        <Row
          icon="boxes"
          title={pool?.label ?? 'Pools'}
          subtitle={pool ? pool.trailing.join(' · ') : 'Smaller payouts more often'}
          trailing={pool ? <Selected /> : undefined}
          chevron={pool !== undefined}
          onClick={onPools}
        />
      )}
      <Row
        icon="share"
        title="Custom Pool"
        subtitle={target?.url ? target.url : 'Address, worker and password'}
        trailing={custom ? <Selected /> : undefined}
        chevron={custom}
        onClick={onCustom}
      />
      {running && (
        <>
          <GroupTitle>Connect a Miner</GroupTitle>
          <p className="line-clamp-2 text-[14px] leading-[1.25] text-ink-2">{poolAddressInfo}</p>
          <ValueRow
            label="Pool Address"
            value={poolUrl || none}
            onClick={poolUrl ? () => void copyText(poolUrl) : undefined}
          />
          <ValueRow label="Worker" value="Any name" />
          <ValueRow label="Password" value="x" onClick={() => void copyText('x')} />
          {custom && <ValueRow label="Pool Worker" value={target?.worker ?? ''} />}
        </>
      )}
      {!custom && (
        <ValueRow
          label="Payout Address"
          value={payout ? truncateMiddle(payout) : none}
          title={payout || undefined}
          onClick={payout ? () => void copyText(payout) : undefined}
        />
      )}
    </div>
  );
}

/** The pools that the work can go to, with a search. */
function PoolChoicePanel({
  items,
  selected,
  onChoose,
  onClose,
  onBack,
}: {
  items: TargetItem[];
  selected: string;
  onChoose: (key: string) => void;
  onClose: () => void;
  onBack?: () => void;
}) {
  const [query, setQuery] = useState('');
  const q = query.trim().toLowerCase();
  const pools = items.filter((item) => item.section === 'Pools' && item.search.toLowerCase().includes(q));
  return (
    <Panel title="Pools" onClose={onClose} onBack={onBack}>
      <p className="line-clamp-3 text-[14px] leading-[1.25] text-ink-2">{targetDescription('')}</p>
      <div className="pt-3 pb-2">
        <Field value={query} onChange={setQuery} placeholder="Search pools" />
      </div>
      {pools.length === 0 ? (
        <Empty>No pool found</Empty>
      ) : (
        <ul aria-label="Pools" className="flex flex-col">
          {pools.map((item) => (
            <li key={item.value}>
              <ChoiceRow
                icon="boxes"
                title={item.label}
                subtitle={item.trailing.join(' · ')}
                selected={item.value === selected}
                onClick={() => onChoose(item.value)}
              />
            </li>
          ))}
        </ul>
      )}
    </Panel>
  );
}

/** The form that sends the work to a pool that the user types in. */
function CustomPoolPanel({
  fields,
  onChange,
  error,
  onMine,
  onClose,
  onBack,
}: {
  fields: CustomFields;
  onChange: (fields: CustomFields) => void;
  error: string | null;
  onMine: () => Promise<void>;
  onClose: () => void;
  onBack?: () => void;
}) {
  const [saving, setSaving] = useState(false);
  const mine = async () => {
    setSaving(true);
    try {
      await onMine();
    } finally {
      setSaving(false);
    }
  };
  return (
    <Panel
      title="Custom Pool"
      onClose={onClose}
      onBack={onBack}
      busy={saving}
      footer={<Button label="Mine to This Pool" loading={saving} onClick={() => void mine()} />}
    >
      <p className="line-clamp-3 pb-3 text-[14px] leading-[1.25] text-ink-2">{targetDescription(customKey)}</p>
      <Fields>
        <Field
          label="Pool Address"
          value={fields.url}
          placeholder="stratum+tcp://"
          onChange={(url) => onChange({ ...fields, url })}
        />
        <Field
          label="Worker"
          value={fields.worker}
          placeholder="address.worker"
          onChange={(worker) => onChange({ ...fields, worker })}
        />
        <Field
          label="Password"
          value={fields.password}
          placeholder="x"
          onChange={(password) => onChange({ ...fields, password })}
        />
      </Fields>
      <div className="pt-3">
        <FormError error={error} />
      </div>
    </Panel>
  );
}

/** The settings of the stratum server. */
function MiningSettingsPanel({
  status,
  onSaved,
  onClose,
  onBack,
}: {
  status: GetStratumStatusResponse | undefined;
  onSaved: () => Promise<void>;
  onClose: () => void;
  onBack?: () => void;
}) {
  const stratum = useClient(StratumService);
  const settings = status?.settings;
  const [port, setPort] = useState(`${settings?.port ?? ''}`);
  const [threads, setThreads] = useState(`${settings?.cpuThreads ?? ''}`);
  const [minDifficulty, setMinDifficulty] = useState(
    settings && settings.minDifficulty > 0 ? `${Math.round(settings.minDifficulty)}` : '',
  );
  const [cpuMining, setCpuMining] = useState(settings?.cpuMining ?? false);
  const [keepMining, setKeepMining] = useState(settings?.keepMiningOnClose ?? false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const save = async () => {
    const parsed = parseMiningSettings({ port, threads, minDifficulty });
    if ('error' in parsed) {
      setError(parsed.error);
      return;
    }
    setSaving(true);
    setError(null);
    try {
      await stratum.setMiningSettings({
        port: parsed.port,
        cpuMining,
        cpuThreads: parsed.threads,
        keepMiningOnClose: keepMining,
        minDifficulty: parsed.minDifficulty,
      });
      await onSaved();
      onClose();
    } catch (err) {
      setError(errorText(err));
    } finally {
      setSaving(false);
    }
  };
  return (
    <Panel
      title="Mining Settings"
      onClose={onClose}
      onBack={onBack}
      busy={saving}
      footer={<Button label="Save" loading={saving} onClick={status ? () => void save() : null} />}
    >
      <Fields>
        <Field label="Port" value={port} placeholder="3333" inputMode="numeric" onChange={setPort} />
        <Field
          label="Minimum Difficulty"
          value={minDifficulty}
          placeholder="8192"
          inputMode="numeric"
          onChange={setMinDifficulty}
        />
        <Field label="CPU Threads" value={threads} placeholder="4" inputMode="numeric" onChange={setThreads} />
      </Fields>
      <SwitchRow icon="pickaxe" title="Mine with This Computer" value={cpuMining} onChange={setCpuMining} />
      <SwitchRow icon="clock" title="Keep Mining When BitWindow Closes" value={keepMining} onChange={setKeepMining} />
      <FormError error={error} />
    </Panel>
  );
}
