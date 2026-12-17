'use client';

import { useRouter } from 'next/navigation';
import { useEffect, useRef, useState } from 'react';
import { CoinNewsCard } from '@/components/coin-news';
import { CaretLeftIcon, CaretRightIcon } from '@/components/icons';
import { useMoney } from '@/components/news-parts';
import { RemoteEnforcerDialog, useSoftForkStatuses } from '@/components/settings-soft-forks';
import { SmallButton } from '@/components/settings-ui';
import { AmountBlock, Card, copyText, cx, DetailGroup, DetailLine, InlineError, SidePanel, StatusCell, StatusChip } from '@/components/ui';
import type { DrivechainEvent } from '@/gen/drivechain/v1/drivechain_pb';
import { DrivechainEventKind } from '@/gen/drivechain/v1/drivechain_pb';
import { formatTime, groupThousands, shortId } from '@/lib/format';
import {
  activityDetail,
  activityHash,
  activityId,
  activityTime,
  activityWhat,
  chainActivity,
  type DrivechainTab,
  drivechainAcks,
  drivechainAmount,
  drivechainBmmFee,
  drivechainEmptyText,
  drivechainEventId,
  drivechainEventLines,
  drivechainEventStatus,
  drivechainEventsOf,
  drivechainEventTitle,
  drivechainTabs,
  shortHash,
  softForks,
} from '@/lib/overview';
import { useChainActivity, useDrivechainActivity, useFireplaceStats } from '@/lib/overview-queries';
import { usePhone } from '@/lib/phone';
import quotes from '@/lib/quotes.json';
import { settingsPath } from '@/lib/settings';

const quoteInterval = 5 * 60_000;

/** A Bitcoin or liberty quote. It goes to the next quote every 5 minutes; the arrows change it. */
export function QuoteBar() {
  const [index, setIndex] = useState(0);
  useEffect(() => {
    const timer = setTimeout(() => setIndex((index + 1) % quotes.length), quoteInterval);
    return () => clearTimeout(timer);
  }, [index]);
  const step = (delta: number) => setIndex((index + delta + quotes.length) % quotes.length);
  const quote = quotes[index];
  const arrow = 'flex h-6 w-6 shrink-0 items-center justify-center rounded-control text-ink-2 hover:bg-canvas hover:text-ink';
  return (
    <div className="flex min-h-14 shrink-0 items-center rounded-card border border-line bg-sunken p-2">
      <button type="button" aria-label="Previous quote" className={arrow} onClick={() => step(-1)}>
        <CaretLeftIcon size={10} />
      </button>
      <div className="flex min-w-0 flex-1 flex-col items-center gap-0.5 px-3 text-center text-[12px]">
        <div className="line-clamp-2 italic">{quote.quote}</div>
        <div className="truncate text-ink-2">{`— ${quote.author}`}</div>
      </div>
      <button type="button" aria-label="Next quote" className={arrow} onClick={() => step(1)}>
        <CaretRightIcon size={10} />
      </button>
    </div>
  );
}

/** The counts of the last day and week. */
export function FireplaceStrip() {
  const phone = usePhone();
  const { stats, failed } = useFireplaceStats();
  const value = (read: (s: NonNullable<typeof stats>) => bigint) => (stats ? `${read(stats)}` : '-');
  const subtitle = (period: string) => (failed ? 'Could not read the stats' : period);
  const tiles = [
    { title: 'New transactions', value: value((s) => s.transactionCount24h), subtitle: subtitle('Last 24 hours') },
    { title: 'New coinnews', value: value((s) => s.coinnewsCount7d), subtitle: subtitle('Last 7 days') },
    { title: 'Number of blocks', value: value((s) => s.blockCount24h), subtitle: subtitle('Last 24 hours') },
  ];
  if (phone) {
    return (
      <Card className="flex shrink-0 flex-col px-4">
        {tiles.map((t, i) => (
          <div key={t.title} className={cx('flex items-center gap-3 py-3', i > 0 && 'border-t border-sunken')}>
            <div className="flex min-w-0 flex-1 flex-col">
              <div className="text-[13px]">{t.title}</div>
              <div className="text-[12px] text-ink-2">{t.subtitle}</div>
            </div>
            <div className="text-[15px] font-semibold">{t.value}</div>
          </div>
        ))}
      </Card>
    );
  }
  return (
    <Card className="grid shrink-0 grid-cols-3 gap-3 p-4">
      {tiles.map((t) => (
        <div key={t.title} className="flex flex-col gap-1">
          <div className="text-[12px] text-ink-2">{t.title}</div>
          <div className="text-[22px] leading-[28px] font-semibold">{t.value}</div>
          <div className="text-[12px] text-ink-2">{t.subtitle}</div>
        </div>
      ))}
    </Card>
  );
}

function CardTitle({ children }: { children: string }) {
  return <h2 className="text-[15px] font-semibold">{children}</h2>;
}

const timeColumnMinWidth = 520;

/** The latest blocks and transactions in one table. */
export function ChainActivityCard({ className }: { className?: string }) {
  const { blocks, txs, error } = useChainActivity();
  const rows = chainActivity(blocks, txs);
  const table = useRef<HTMLDivElement>(null);
  const [wide, setWide] = useState(true);
  useEffect(() => {
    const el = table.current;
    if (!el) {
      return;
    }
    const observer = new ResizeObserver(() => setWide(el.clientWidth >= timeColumnMinWidth));
    observer.observe(el);
    return () => observer.disconnect();
  }, []);
  const columns = wide
    ? 'grid grid-cols-[110px_110px_minmax(0,1fr)_80px] items-center gap-x-4'
    : 'grid grid-cols-[100px_minmax(0,1fr)_80px] items-center gap-x-4';
  return (
    <Card className={cx('flex min-h-0 min-w-0 flex-col', className)}>
      <div className="flex h-[52px] shrink-0 items-center px-4">
        <CardTitle>Latest Chain Activity</CardTitle>
      </div>
      {error && (
        <div className="px-4 pb-2">
          <InlineError>{error}</InlineError>
        </div>
      )}
      <div
        role="table"
        aria-label="Latest Chain Activity"
        ref={table}
        className="flex min-h-0 flex-1 flex-col overflow-auto px-2 pb-2"
      >
        <div role="row" className={cx(columns, 'sticky top-0 h-[30px] shrink-0 border-b border-sunken bg-surface px-[10px] text-[12px] text-ink-2')}>
          {wide && <span>Time</span>}
          <span>What</span>
          <span>Hash</span>
          <span className="text-right">Detail</span>
        </div>
        {rows.length === 0 && !error && <div className="py-4 text-center text-[13px] text-ink-2">No blocks or transactions yet</div>}
        {rows.map((row) => (
          <div key={activityId(row)} role="row" className={cx(columns, 'h-[36px] shrink-0 border-b border-sunken px-[10px] text-[13px]')}>
            {wide && <span className="whitespace-nowrap">{formatTime(activityTime(row))}</span>}
            <span className="whitespace-nowrap">{activityWhat(row)}</span>
            <span className="truncate" title={activityHash(row)}>
              {shortHash(activityHash(row))}
            </span>
            <span className="text-right whitespace-nowrap">{activityDetail(row)}</span>
          </div>
        ))}
      </div>
    </Card>
  );
}

/** Each soft fork and the state of its enforcer. */
export function SoftForksCard({ className }: { className?: string }) {
  const router = useRouter();
  const { nodeMode, status, editable } = useSoftForkStatuses();
  const [dialog, setDialog] = useState(false);
  const columns = 'grid grid-cols-[2fr_3fr_3fr] items-center gap-x-3';
  return (
    <Card className={cx('flex min-w-0 flex-col', className)}>
      <div className="flex h-[52px] shrink-0 items-center justify-between gap-3 px-4">
        <CardTitle>Soft forks</CardTitle>
        <SmallButton variant="secondary" onClick={() => router.push(settingsPath('soft-forks'))}>
          Manage
        </SmallButton>
      </div>
      <div className="flex flex-col px-4 pb-3">
        <div className={cx(columns, 'border-b border-sunken py-2 text-[12px] text-ink-2')}>
          <span>Soft fork</span>
          <span>Status</span>
          <span>Enforcer</span>
        </div>
        {nodeMode.error && <InlineError>{`Could not read the node mode: ${nodeMode.error.message}`}</InlineError>}
        {softForks.map((fork) => {
          const s = status(fork);
          return (
            <div key={fork.name} className={cx(columns, 'border-b border-sunken py-2')}>
              <span className="text-[13px]">{fork.name}</span>
              <StatusCell tone={s.tone} label={s.label} detail={s.detail} onDetail={editable(fork) ? () => setDialog(true) : undefined} />
              <span className="truncate text-[12px]">{fork.binaryName}</span>
            </div>
          );
        })}
      </div>
      {dialog && <RemoteEnforcerDialog onClose={() => setDialog(false)} />}
    </Card>
  );
}

function eventTime(e: DrivechainEvent): string {
  return e.blockTime === 0n ? '—' : formatTime(new Date(Number(e.blockTime) * 1000));
}

/** The drivechain events of the last blocks, by tab. A click on a row opens the event. */
export function DrivechainActivityCard({
  className,
  selected,
  onSelect,
}: {
  className?: string;
  selected: string | null;
  onSelect: (event: DrivechainEvent) => void;
}) {
  const { events, loading, error } = useDrivechainActivity();
  const { coin } = useMoney();
  const [tab, setTab] = useState<DrivechainTab>('Overview');
  const shown = drivechainEventsOf(events, tab);
  const columns = 'grid grid-cols-[130px_minmax(0,1fr)_70px] items-center gap-x-4';
  return (
    <Card className={cx('flex min-h-0 min-w-0 flex-col', className)}>
      <div className="flex h-[52px] shrink-0 items-center px-4">
        <CardTitle>Drivechain Activity</CardTitle>
      </div>
      <div role="tablist" className="mx-4 mb-2 flex shrink-0 gap-[22px] overflow-x-auto border-b border-line">
        {drivechainTabs.map((t) => (
          <button
            key={t}
            type="button"
            role="tab"
            aria-selected={t === tab}
            onClick={() => setTab(t)}
            className={cx('relative h-8 shrink-0 text-[13px]', t === tab ? 'text-ink' : 'text-ink-2 hover:text-ink')}
          >
            {t}
            {t === tab && <span className="absolute right-0 bottom-0 left-0 h-[2px] rounded-full bg-accent/60" />}
          </button>
        ))}
      </div>
      <div role="table" aria-label="Drivechain Activity" className="flex min-h-0 flex-1 flex-col overflow-auto px-2 pb-2">
        <div role="row" className={cx(columns, 'sticky top-0 h-[30px] shrink-0 border-b border-sunken bg-surface px-[10px] text-[12px] text-ink-2')}>
          <span>Event</span>
          <span>Detail</span>
          <span className="text-right">Block</span>
        </div>
        {loading && <div className="py-4 text-center text-[13px] text-ink-2">Waiting for the enforcer to read the drivechain events..</div>}
        {!loading && shown.length === 0 && <div className="py-4 text-center text-[13px] text-ink-2">{drivechainEmptyText(tab)}</div>}
        {shown.map((e) => {
          const id = drivechainEventId(e);
          const [main, rest] = drivechainEventLines(e, coin);
          return (
            <button
              key={id}
              type="button"
              role="row"
              onClick={() => onSelect(e)}
              className={cx(columns, 'min-h-[44px] shrink-0 border-b border-sunken px-[10px] py-1 text-left hover:bg-canvas', selected === id && 'bg-canvas')}
            >
              <span className="flex min-w-0 flex-col">
                <span className="truncate text-[13px]">{drivechainEventTitle(e.kind)}</span>
                <span className="truncate text-[12px] text-ink-2">{eventTime(e)}</span>
              </span>
              <span className="flex min-w-0 flex-col">
                <span className="truncate text-[13px]">{main}</span>
                {rest && <span className="truncate text-[12px] text-ink-2">{rest}</span>}
              </span>
              <span className="text-right text-[13px]">{groupThousands(e.blockHeight)}</span>
            </button>
          );
        })}
      </div>
      {error && <div className="px-4 pb-3 text-[12px] text-ink-2">{error}</div>}
    </Card>
  );
}

/** One drivechain event in the side panel. */
export function DrivechainEventPanel({ event: e, onClose }: { event: DrivechainEvent; onClose: () => void }) {
  const { coin, subunits } = useMoney();
  const amount = drivechainAmount(e, coin);
  const [status, tone] = drivechainEventStatus(e);
  const [copied, setCopied] = useState<string | null>(null);
  const copyLine = (label: string, value: string) => (
    <DetailLine
      label={label}
      title={value}
      value={
        <button
          type="button"
          className="hover:text-accent"
          onClick={async () => {
            await copyText(value);
            setCopied(value);
          }}
        >
          {shortId(value)}
        </button>
      }
    />
  );
  const fee = drivechainBmmFee(e, coin);
  return (
    <SidePanel title={drivechainEventTitle(e.kind)} onClose={onClose}>
      {amount && <AmountBlock amount={amount} subunits={subunits(e.amountSatoshi)} />}
      <StatusChip tone={tone} label={status} />
      <DetailGroup title="Details">
        {e.blockTime !== 0n && <DetailLine label="Date" value={eventTime(e)} />}
        <DetailLine label="Sidechain" value={`${e.sidechainName} · slot ${e.slot}`} />
        {e.m6id !== '' && copyLine('Bundle', e.m6id)}
        {e.ackThreshold !== 0 && <DetailLine label="Acks" value={drivechainAcks(e)} />}
        {e.kind === DrivechainEventKind.WITHDRAWAL_PAID && <DetailLine label="Payouts" value={`${e.payoutCount}`} />}
        {e.kind === DrivechainEventKind.WITHDRAWAL_VOTE && <DetailLine label="Blocks left" value={groupThousands(e.blocksLeft)} />}
        {e.kind === DrivechainEventKind.SIDECHAIN_PROPOSAL && <DetailLine label="Age" value={`${groupThousands(e.age)} blocks`} />}
        {e.address !== '' && copyLine('Address', e.address)}
        {e.bmmCommitment !== '' && copyLine('h*', e.bmmCommitment)}
        {fee && <DetailLine label="Fee" value={fee} />}
        {e.txid !== '' && copyLine('TXID', e.txid)}
        <DetailLine label="Block" value={groupThousands(e.blockHeight)} />
      </DetailGroup>
      {copied && <div className="text-[12px] text-ink-2 break-all">{`Copied ${copied}`}</div>}
    </SidePanel>
  );
}

/** The Overview page: quote, stats, Coin News, drivechain and chain activity, and the soft forks. */
export function Overview() {
  const phone = usePhone();
  const { events } = useDrivechainActivity();
  const [selected, setSelected] = useState<string | null>(null);
  const event = events.find((e) => drivechainEventId(e) === selected) ?? null;
  return (
    <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
      <div className={cx('flex min-w-0 flex-1 flex-col gap-3', phone && event && 'hidden')}>
        <QuoteBar />
        <FireplaceStrip />
        <div className="grid shrink-0 grid-cols-1 gap-3 xl:grid-cols-2">
          <CoinNewsCard className="max-h-[440px] md:h-[440px]" />
          <DrivechainActivityCard className="max-h-[440px] md:h-[440px]" selected={selected} onSelect={(e) => setSelected(drivechainEventId(e))} />
        </div>
        <div className="grid shrink-0 grid-cols-1 gap-3 xl:grid-cols-[2fr_1fr]">
          <ChainActivityCard className="max-h-[440px] md:h-[440px]" />
          <SoftForksCard className="self-start" />
        </div>
      </div>
      {event && <DrivechainEventPanel key={selected} event={event} onClose={() => setSelected(null)} />}
    </div>
  );
}
