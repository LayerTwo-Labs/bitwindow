'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { ListCard, Panel, ToolPage } from '@/components/modern/page';
import { Amount, BigValue, Button, Card, Empty, FormError, PillTabs, Row, ValueRow } from '@/components/modern/parts';
import { copyText } from '@/components/ui';
import type { MiningPool, MiningPoolShare } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { StratumService, TargetKind } from '@/gen/stratum/v1/stratum_pb';
import { NodeMode } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useAppRouter } from '@/lib/app-router';
import { groupThousands } from '@/lib/format';
import {
  formatHashrate,
  formatPoolFee,
  formatShare,
  networkHashrateText,
  poolBlocksText,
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
import { useNodeMode } from '@/lib/queries';
import { useClient } from '@/lib/rpc';

const windowTabs = poolWindows.map((w) => ({ id: poolWindowLabel(w), label: poolWindowLabel(w) }));

/** The pools on the network and the share of recent blocks each one mined. */
export function PoolsPage() {
  const router = useAppRouter();
  const queryClient = useQueryClient();
  const stratum = useClient(StratumService);
  const nodeMode = useNodeMode();
  const stratumKind = useMiningKind() === 'stratum';
  const [window, setWindow] = usePoolWindow();
  const pools = useMiningPools(window);
  const status = useStratumStatus(stratumKind);
  const catalog = useStratumTargets(stratumKind);
  const mines = stratumKind && catalog.data !== undefined;
  const [selected, setSelected] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);
  const light = nodeMode.data?.mode === NodeMode.LIGHT;
  const data = pools.data;
  const shares = data?.pools ?? [];

  const target = status.data?.target;
  const targetUrl =
    target?.kind === TargetKind.POOL
      ? (catalog.data?.find((p) => p.id === target.poolId)?.url ?? null)
      : target?.kind === TargetKind.CUSTOM
        ? target.url
        : null;
  const running = status.data?.running === true;
  const targetText = (pool: MiningPool): string | null =>
    !mines || pool.stratumUrl === '' || !samePoolUrl(pool.stratumUrl, targetUrl ?? '')
      ? null
      : running
        ? 'Mining here'
        : 'Selected';

  // A pool the catalog knows becomes the target; any other opens the custom pool form.
  const mineHere = async (pool: MiningPool) => {
    const known = catalog.data?.find((c) => samePoolUrl(c.url, pool.stratumUrl));
    if (!known) {
      router.push(`/mining?pool=${encodeURIComponent(pool.stratumUrl)}`);
      return;
    }
    setActionError(null);
    try {
      await stratum.setTarget({ target: { kind: TargetKind.POOL, poolId: known.id } });
      await queryClient.invalidateQueries({ queryKey: miningKeys.stratum });
    } catch (err) {
      setActionError(`Could not change where the work goes: ${errorText(err)}`);
    }
  };

  const panel =
    selected === null ? undefined : (
      <PoolPanel
        share={shares.find((s) => s.pool?.slug === selected) ?? null}
        blockCount={data?.blockCount ?? 0}
        target={(pool) => targetText(pool)}
        canMine={mines}
        actionError={actionError}
        onMineHere={(pool) => void mineHere(pool)}
        onClose={() => setSelected(null)}
      />
    );

  return (
    <ToolPage title="Mining Pools" panel={panel} phonePage>
      {light ? (
        <Card>
          <Empty>Pools needs a full node.</Empty>
        </Card>
      ) : (
        <ListCard
          title="Pools on the Network"
          trailing={
            data && data.blockCount > 0 ? (
              <span className="text-[14px] text-ink-2">{networkHashrateText(data.networkHashrate)}</span>
            ) : undefined
          }
          top={
            <div className="flex flex-col">
              <PillTabs
                tabs={windowTabs}
                selected={poolWindowLabel(window)}
                onChange={(label) => setWindow(poolWindows.find((w) => poolWindowLabel(w) === label) ?? window)}
              />
              <div className="flex flex-col py-2 text-[14px] leading-[1.25] text-ink-2">
                {data && <span className="line-clamp-3">{poolsSubtitle(data.blockCount, data.registrySource)}</span>}
                {data && data.blockCount > 0 && (
                  <span>{`Blocks ${groupThousands(data.fromHeight)} to ${groupThousands(data.toHeight)}`}</span>
                )}
                {data && !data.registryAvailable && (
                  <span className="line-clamp-3">
                    This network publishes no pool registry, so every block shows as Unknown.
                  </span>
                )}
              </div>
            </div>
          }
          error={(selected === null ? actionError : null) ?? (pools.error ? errorText(pools.error) : null)}
          empty="No blocks recorded in this window"
        >
          {shares.map((share) => {
            const pool = share.pool;
            const slug = pool?.slug ?? '';
            const status = pool ? targetText(pool) : null;
            return (
              <Row
                key={slug}
                icon="layers"
                title={pool?.name ?? ''}
                subtitle={[status, poolBlocksText(share.blockCount), `${share.emptyBlocks} empty`].filter(Boolean).join(' · ')}
                trailing={<Amount value={formatShare(share.share)} detail={formatHashrate(share.estimatedHashrate)} />}
                chevron
                onClick={() => setSelected(slug)}
              />
            );
          })}
        </ListCard>
      )}
    </ToolPage>
  );
}

/** One pool: its share, its terms and the button that sends the work there. */
function PoolPanel({
  share,
  blockCount,
  target,
  canMine,
  actionError,
  onMineHere,
  onClose,
}: {
  share: MiningPoolShare | null;
  blockCount: number;
  target: (pool: MiningPool) => string | null;
  canMine: boolean;
  actionError: string | null;
  onMineHere: (pool: MiningPool) => void;
  onClose: () => void;
}) {
  const pool = share?.pool;
  if (!share || !pool) {
    return (
      <Panel title="Pool" onClose={onClose}>
        <Empty>No blocks recorded in this window</Empty>
      </Panel>
    );
  }
  const status = target(pool);
  const stratum = pool.stratumUrl;
  return (
    <Panel
      title={pool.name}
      onClose={onClose}
      footer={
        status !== null ? (
          <Button label={status} secondary onClick={null} />
        ) : canMine && stratum !== '' ? (
          <Button label="Mine Here" onClick={() => onMineHere(pool)} />
        ) : undefined
      }
    >
      <BigValue value={formatShare(share.share)} detail={`of the last ${poolBlocksText(blockCount)}`} />
      <FormError error={actionError} />
      <ValueRow label="Blocks" value={`${share.blockCount}`} />
      <ValueRow label="Empty Blocks" value={`${share.emptyBlocks}`} />
      <ValueRow label="Est. Hashrate" value={formatHashrate(share.estimatedHashrate)} />
      <ValueRow label="Fee" value={pool.mode === '' ? '—' : formatPoolFee(pool.feeBps)} />
      <ValueRow label="Mode" value={pool.mode === '' ? '—' : pool.mode} />
      <ValueRow
        label="Stratum"
        value={stratum === '' ? '—' : stratum}
        onClick={stratum === '' ? undefined : () => void copyText(stratum)}
      />
    </Panel>
  );
}
