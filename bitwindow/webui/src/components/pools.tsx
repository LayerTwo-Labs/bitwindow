'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { type Column, DataTable } from '@/components/data-table';
import { errorText } from '@/components/l1-overview';
import { MiningStat, MiningStrip, PasswordActionDialog, TitledCard, ToggleGroup } from '@/components/mining-parts';
import { Button, Card, DetailGroup, DetailLine, SidePanel, StatusChip } from '@/components/ui';
import type { MiningPool, MiningPoolShare } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { StratumService, TargetKind } from '@/gen/stratum/v1/stratum_pb';
import { NodeMode } from '@/gen/walletmanager/v1/walletmanager_pb';
import {
  blocksText,
  formatHashrate,
  formatPoolFee,
  formatShare,
  poolsSubtitle,
  poolWindowLabel,
  poolWindows,
  samePoolUrl,
} from '@/lib/mining';
import {
  miningKeys,
  useMiningKind,
  useMiningPools,
  usePoolWindow,
  useStratumStatus,
  useStratumTargets,
} from '@/lib/mining-queries';
import { usePhone } from '@/lib/phone';
import { useNodeMode } from '@/lib/queries';
import { useClient } from '@/lib/rpc';

const palette = [
  'var(--color-accent)',
  'var(--color-positive)',
  'var(--color-info)',
  '#9f6ef0',
  'var(--color-negative)',
];

/** The colors of the share chart by pool slug. A pool with no block gets none. */
export function shareColors(shares: MiningPoolShare[]): Map<string, string> {
  const mined = shares.filter((s) => s.blockCount > 0);
  return new Map(mined.map((s, i) => [s.pool?.slug ?? '', palette[i % palette.length]]));
}

/** The pools on the network and the share of recent blocks each one mined. */
export function PoolsPage() {
  const router = useRouter();
  const phone = usePhone();
  const queryClient = useQueryClient();
  const stratum = useClient(StratumService);
  const nodeMode = useNodeMode();
  const mines = useMiningKind() === 'stratum';
  const [window, setWindow] = usePoolWindow();
  const pools = useMiningPools(window);
  const status = useStratumStatus(mines);
  const catalog = useStratumTargets(mines);
  const canMine = mines && catalog.data !== undefined;
  const [selected, setSelected] = useState<string | null>(null);
  const [mining, setMining] = useState<{ pool: MiningPool; id: string } | null>(null);
  const light = nodeMode.data?.mode === NodeMode.LIGHT;
  const data = pools.data;
  const shares = data?.pools ?? [];
  const share = shares.find((s) => s.pool?.slug === selected) ?? null;

  const target = status.data?.target;
  const targetUrl =
    target?.kind === TargetKind.POOL
      ? (catalog.data?.find((p) => p.id === target.poolId)?.url ?? null)
      : target?.kind === TargetKind.CUSTOM
        ? target.url
        : null;
  const isTarget = (pool: MiningPool) => samePoolUrl(pool.stratumUrl, targetUrl ?? '');
  const running = status.data?.running === true;

  // A pool the catalog knows becomes the target; any other opens the custom pool form.
  const mineHere = (pool: MiningPool) => {
    const known = catalog.data?.find((c) => samePoolUrl(c.url, pool.stratumUrl));
    if (!known) {
      router.push(`/mining?pool=${encodeURIComponent(pool.stratumUrl)}`);
      return;
    }
    setMining({ pool, id: known.id });
  };

  return (
    <>
      <MiningStrip
        title="Pools on the network"
        subtitle={light || !data ? null : poolsSubtitle(data.blockCount, data.registrySource)}
        error={pools.error ? errorText(pools.error) : null}
        stats={
          !light &&
          data &&
          data.blockCount > 0 && (
            <MiningStat
              label="Network hashrate"
              value={formatHashrate(data.networkHashrate)}
              subtitle={`${blocksText(data.blockCount)} · ${data.fromHeight} to ${data.toHeight}`}
            />
          )
        }
        actions={
          !light && (
            <ToggleGroup
              label="Window"
              items={poolWindows.map((w) => [w, poolWindowLabel(w)])}
              value={window}
              onChange={setWindow}
            />
          )
        }
      />
      {light ? (
        <Card className="flex flex-1 items-center justify-center p-4 text-[13px] text-ink-2">
          Pools needs a full node.
        </Card>
      ) : (
        <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
          {!(phone && share) && (
            <div className="flex min-h-0 min-w-0 flex-1 flex-col gap-3">
              {data && data.blockCount > 0 && (
                <Card className="shrink-0 p-4">
                  <ShareChart shares={shares} />
                </Card>
              )}
              <TitledCard title="Pools" className="min-h-[240px] flex-1 shrink">
                {data && !data.registryAvailable && (
                  <p className="text-[13px] text-ink-2">
                    This network publishes no pool registry, so every block shows as Unknown.
                  </p>
                )}
                <PoolsTable
                  shares={shares}
                  mines={canMine}
                  running={running}
                  isTarget={isTarget}
                  selected={share ? selected : null}
                  onSelect={(s) => setSelected(s.pool?.slug ?? null)}
                  onMineHere={mineHere}
                />
              </TitledCard>
            </div>
          )}
          {share?.pool && (
            <PoolPanel
              share={share}
              canMine={canMine && share.pool.stratumUrl !== ''}
              target={canMine && share.pool.stratumUrl !== '' && isTarget(share.pool)}
              running={running}
              onMineHere={() => share.pool && mineHere(share.pool)}
              onClose={() => setSelected(null)}
            />
          )}
        </div>
      )}
      {mining && (
        <PasswordActionDialog
          id="mine-here-password"
          title="Mine here"
          subtitle={mining.pool.name}
          action="Mine here"
          failure="Could not change where the work goes"
          onRun={async (options) => {
            await stratum.setTarget({ target: { kind: TargetKind.POOL, poolId: mining.id } }, options);
            await queryClient.invalidateQueries({ queryKey: miningKeys.stratum });
          }}
          onClose={() => setMining(null)}
        />
      )}
    </>
  );
}

function ShareChart({ shares }: { shares: MiningPoolShare[] }) {
  const mined = shares.filter((s) => s.blockCount > 0);
  const total = mined.reduce((sum, s) => sum + s.blockCount, 0);
  const r = 40;
  const circumference = 2 * Math.PI * r;
  const gap = mined.length > 1 ? 2 : 0;
  let offset = 0;
  return (
    <div className="flex flex-wrap items-center gap-x-8 gap-y-3">
      <svg
        viewBox="0 0 110 110"
        className="h-[110px] w-[110px] shrink-0 -rotate-90"
        role="img"
        aria-label="Share of blocks"
      >
        {mined.map((s, i) => {
          const length = (s.blockCount / total) * circumference;
          const dash = Math.max(0, length - gap);
          const circle = (
            <circle
              key={s.pool?.slug ?? i}
              cx="55"
              cy="55"
              r={r}
              fill="none"
              stroke={palette[i % palette.length]}
              strokeWidth="28"
              strokeDasharray={`${dash} ${circumference - dash}`}
              strokeDashoffset={-offset}
            />
          );
          offset += length;
          return circle;
        })}
      </svg>
      <div className="flex max-h-[110px] min-w-0 basis-full flex-col gap-1 overflow-y-auto sm:basis-0 sm:flex-1">
        {mined.map((s, i) => (
          <div key={s.pool?.slug ?? i} className="flex items-center gap-2.5 text-[13px]">
            <span className="h-2 w-2 shrink-0 rounded-full" style={{ background: palette[i % palette.length] }} />
            <span className="min-w-0 flex-1 truncate sm:w-[140px] sm:flex-none">{s.pool?.name}</span>
            <span className="w-[56px] shrink-0 text-right">{formatShare(s.share)}</span>
            <span className="w-[80px] shrink-0 text-right text-ink-2">{blocksText(s.blockCount)}</span>
          </div>
        ))}
      </div>
    </div>
  );
}

function PoolsTable({
  shares,
  mines,
  running,
  isTarget,
  selected,
  onSelect,
  onMineHere,
}: {
  shares: MiningPoolShare[];
  mines: boolean;
  running: boolean;
  isTarget: (pool: MiningPool) => boolean;
  selected: string | null;
  onSelect: (share: MiningPoolShare) => void;
  onMineHere: (pool: MiningPool) => void;
}) {
  const colors = shareColors(shares);
  const dash = (pool: MiningPool | undefined, text: string) => (pool?.mode ? text : '—');
  const columns: Column<MiningPoolShare>[] = [
    {
      key: 'pool',
      label: 'Pool',
      width: '180px',
      cell: (s) => (
        <span className="flex min-w-0 items-center gap-2">
          <span
            className="h-[7px] w-[7px] shrink-0 rounded-full"
            style={{ background: colors.get(s.pool?.slug ?? '') ?? 'var(--color-disabled)' }}
          />
          <span className="truncate">{s.pool?.name}</span>
        </span>
      ),
    },
    { key: 'share', label: 'Share', width: '70px', cell: (s) => formatShare(s.share), right: true },
    { key: 'blocks', label: 'Blocks', width: '60px', cell: (s) => `${s.blockCount}`, right: true },
    { key: 'empty', label: 'Empty blocks', width: '100px', cell: (s) => `${s.emptyBlocks}`, right: true },
    {
      key: 'hashrate',
      label: 'Est. hashrate',
      width: '110px',
      cell: (s) => formatHashrate(s.estimatedHashrate),
      right: true,
    },
    {
      key: 'fee',
      label: 'Fee',
      width: '60px',
      cell: (s) => dash(s.pool, formatPoolFee(s.pool?.feeBps ?? 0)),
      right: true,
    },
    { key: 'mode', label: 'Mode', width: '80px', cell: (s) => dash(s.pool, s.pool?.mode ?? '') },
    {
      key: 'stratum',
      label: 'Stratum',
      width: '260px',
      cell: (s) => <span className="font-mono">{s.pool?.stratumUrl || '—'}</span>,
    },
    ...(mines
      ? [
          {
            key: 'status',
            label: '',
            width: '100px',
            cell: (s: MiningPoolShare) =>
              s.pool?.stratumUrl && isTarget(s.pool) ? (
                <span className={running ? 'text-positive' : undefined}>{running ? 'Mining here' : 'Selected'}</span>
              ) : (
                ''
              ),
          },
        ]
      : []),
  ];
  return (
    <DataTable
      label="Pools"
      columns={columns}
      rows={shares}
      rowId={(s) => s.pool?.slug ?? ''}
      empty="No blocks recorded in this window"
      selected={selected}
      onSelect={onSelect}
      menu={
        mines
          ? (s) =>
              s.pool && s.pool.stratumUrl !== '' && !isTarget(s.pool)
                ? [{ label: 'Mine here', onSelect: () => s.pool && onMineHere(s.pool) }]
                : []
          : undefined
      }
    />
  );
}

/** The panel of one pool: its share, the one "Mine here" action and its details. */
function PoolPanel({
  share,
  canMine,
  target,
  running,
  onMineHere,
  onClose,
}: {
  share: MiningPoolShare;
  canMine: boolean;
  target: boolean;
  running: boolean;
  onMineHere: () => void;
  onClose: () => void;
}) {
  const pool = share.pool;
  const dash = (text: string) => (pool?.mode ? text : '—');
  return (
    <SidePanel title={pool?.name ?? ''} onClose={onClose}>
      <div className="flex flex-col gap-0.5">
        <div className="text-[24px] leading-8 font-semibold">{formatShare(share.share)}</div>
        <div className="text-[15px] text-ink-2">{blocksText(share.blockCount)}</div>
      </div>
      {target ? (
        <StatusChip tone={running ? 'success' : 'neutral'} label={running ? 'Mining here' : 'Selected'} />
      ) : (
        canMine && <Button onClick={onMineHere}>Mine here</Button>
      )}
      <DetailGroup title="Details">
        <DetailLine label="Share" value={formatShare(share.share)} />
        <DetailLine label="Blocks" value={`${share.blockCount}`} />
        <DetailLine label="Empty blocks" value={`${share.emptyBlocks}`} />
        <DetailLine label="Est. hashrate" value={formatHashrate(share.estimatedHashrate)} />
        <DetailLine label="Fee" value={dash(formatPoolFee(pool?.feeBps ?? 0))} />
        <DetailLine label="Mode" value={dash(pool?.mode ?? '')} />
        <DetailLine label="Stratum" value={<span className="break-all">{pool?.stratumUrl || '—'}</span>} />
      </DetailGroup>
    </SidePanel>
  );
}
