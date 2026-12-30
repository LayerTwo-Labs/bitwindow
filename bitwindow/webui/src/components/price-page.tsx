'use client';

import { useQuery } from '@tanstack/react-query';
import { type PointerEvent, useState, useSyncExternalStore } from 'react';
import { Icon } from '@/components/modern/icon';
import type { ModernIconName } from '@/components/modern/icon-paths';
import { useBack } from '@/components/modern/page';
import { RoundButton } from '@/components/modern/parts';
import { cx } from '@/components/ui';
import { useElementSize } from '@/lib/element-size';
import { publicMode } from '@/lib/mode';
import { usePrice } from '@/lib/overview-queries';
import { usePhone } from '@/lib/phone';
import { formatUsd } from '@/lib/price';
import {
  type Candle,
  type ChartKind,
  type ChartPeriod,
  candleBodyShare,
  candleStepPx,
  candleTimeText,
  changeText,
  chartKindKey,
  chartPeriods,
  defaultPeriod,
  type LinePoint,
  mergeCandles,
  nearestIndex,
  ohlcValues,
  type PriceSeries,
  parseChartKind,
  periodOfChart,
  pointTimeText,
  priceSeries,
  trendOf,
} from '@/lib/price-history';
import { usePublicSession } from '@/lib/rpc';

const chartHeight = 220;
const historyPollMs = 60_000;

const kindListeners = new Set<() => void>();

function subscribeKind(listener: () => void): () => void {
  kindListeners.add(listener);
  return () => kindListeners.delete(listener);
}

/** The chart type that the user picked last. */
export function useChartKind(): [ChartKind, (kind: ChartKind) => void] {
  const kind = useSyncExternalStore(
    subscribeKind,
    () => parseChartKind(window.localStorage.getItem(chartKindKey)),
    () => 'line' as const,
  );
  const set = (next: ChartKind) => {
    window.localStorage.setItem(chartKindKey, next);
    for (const l of kindListeners) {
      l();
    }
  };
  return [kind, set];
}

/** The price history of one period from the gateway. Public mode only. */
export function usePriceHistory(period: ChartPeriod, pollMs = historyPollMs) {
  const session = usePublicSession();
  return useQuery({
    queryKey: ['price-history', period],
    queryFn: () => session.prices.getPriceHistory({ period: periodOfChart[period] }),
    refetchInterval: pollMs,
  });
}

/** What the pointer holds: a point of the line or a candle. */
type Hold = { kind: 'point'; point: LinePoint } | { kind: 'candle'; candle: Candle } | null;

export const trendStroke = { up: 'var(--color-positive)', down: 'var(--color-negative)' } as const;
const trendText = { up: 'text-positive', down: 'text-negative' } as const;

/**
 * The price, the chart and its controls. series is undefined while it loads or after a failed read, and null when
 * the server has no history. onCard draws the parts for a surface panel, not for the page background.
 */
export function PriceView({
  price,
  series,
  period,
  onPeriod,
  kind,
  onKind,
  onCard = false,
}: {
  price: number | null;
  series: PriceSeries | null | undefined;
  period: ChartPeriod;
  onPeriod: (period: ChartPeriod) => void;
  kind: ChartKind;
  onKind: (kind: ChartKind) => void;
  onCard?: boolean;
}) {
  const [hold, setHold] = useState<Hold>(null);
  const shown = price ?? series?.points[series.points.length - 1]?.usd ?? null;
  const trend = series && shown !== null ? trendOf(shown - series.open) : 'up';
  const held = hold?.kind === 'point' ? hold.point.usd : hold?.kind === 'candle' ? hold.candle.close : null;
  const big = held ?? shown;
  return (
    <div className="flex flex-col gap-6">
      <div data-testid="price-block" className="flex h-[92px] shrink-0 flex-col gap-1">
        <span className="h-12 text-[40px] leading-[48px] font-medium">{big === null ? '' : formatUsd(big)}</span>
        {hold?.kind === 'candle' ? (
          <>
            <span className="flex gap-3 text-[15px] leading-5">
              {ohlcValues(hold.candle).map(([label, value]) => (
                <span key={label} className="flex gap-1">
                  <span className="text-ink-2">{label}</span>
                  <span className="font-medium">{value}</span>
                </span>
              ))}
            </span>
            <span className="text-[13px] leading-4 text-ink-2">{candleTimeText(hold.candle)}</span>
          </>
        ) : (
          <span
            className={cx('min-h-5 text-[15px] leading-5', hold || !series ? 'text-ink-2' : trendText[trend])}
          >
            {hold?.kind === 'point' && series
              ? pointTimeText(hold.point, series.bucketMs)
              : series === null
                ? 'No price history yet.'
                : series && shown !== null
                  ? changeText(shown, series.open, period)
                  : ''}
          </span>
        )}
      </div>
      <PriceChart series={series ?? null} kind={kind} trend={trend} hold={hold} onHold={setHold} onCard={onCard} />
      <div className="flex items-center gap-2">
        <div className="flex min-w-0 flex-1 justify-between">
          {chartPeriods.map((p) => (
            <button
              key={p}
              type="button"
              aria-pressed={p === period}
              className={cx(
                'rounded-full px-3.5 py-2 text-[15px] leading-5',
                p === period ? cx('font-medium text-ink', onCard ? 'bg-canvas' : 'bg-surface') : 'text-ink-2',
              )}
              onClick={() => {
                setHold(null);
                onPeriod(p);
              }}
            >
              {p}
            </button>
          ))}
        </div>
        <div className={cx('flex shrink-0 gap-0.5 rounded-full p-[3px]', onCard ? 'bg-canvas' : 'bg-surface')}>
          <KindButton icon="chartLine" label="Line chart" on={kind === 'line'} onCard={onCard} onClick={() => onKind('line')} />
          <KindButton
            icon="chartCandles"
            label="Candlestick chart"
            on={kind === 'candles'}
            onCard={onCard}
            onClick={() => onKind('candles')}
          />
        </div>
      </div>
    </div>
  );
}

function KindButton({
  icon,
  label,
  on,
  onCard,
  onClick,
}: {
  icon: ModernIconName;
  label: string;
  on: boolean;
  onCard: boolean;
  onClick: () => void;
}) {
  return (
    <button
      type="button"
      aria-label={label}
      title={label}
      aria-pressed={on}
      className={cx(
        'flex h-8 w-9 items-center justify-center rounded-full',
        on ? cx('text-ink', onCard ? 'bg-surface' : 'bg-canvas') : 'text-ink-2',
      )}
      onClick={onClick}
    >
      <Icon name={icon} size={20} />
    </button>
  );
}

function PriceChart({
  series,
  kind,
  trend,
  hold,
  onHold,
  onCard,
}: {
  series: PriceSeries | null;
  kind: ChartKind;
  trend: 'up' | 'down';
  hold: Hold;
  onHold: (hold: Hold) => void;
  onCard: boolean;
}) {
  const [ref, { width }] = useElementSize<HTMLDivElement>();
  const ready = series !== null && width > 0;
  const candles = series && width > 0 ? mergeCandles(series.candles, Math.floor(width / candleStepPx)) : [];
  const move = (e: PointerEvent<HTMLDivElement>) => {
    if (!series) {
      return;
    }
    const box = e.currentTarget.getBoundingClientRect();
    const fraction = Math.min(Math.max((e.clientX - box.left) / Math.max(1, box.width), 0), 1);
    if (kind === 'line') {
      const times = series.points.map((p) => p.at);
      const at = times[0] + fraction * (times[times.length - 1] - times[0]);
      onHold({ kind: 'point', point: series.points[nearestIndex(times, at)] });
    } else {
      onHold({ kind: 'candle', candle: candles[Math.min(candles.length - 1, Math.floor(fraction * candles.length))] });
    }
  };
  return (
    <div
      ref={ref}
      style={{ height: chartHeight }}
      className="relative w-full touch-none select-none"
      onPointerMove={move}
      onPointerDown={move}
      onPointerLeave={() => onHold(null)}
      onPointerUp={(e) => e.pointerType !== 'mouse' && onHold(null)}
    >
      {ready && (
        <svg
          role="img"
          aria-label={kind === 'line' ? 'Line chart' : 'Candlestick chart'}
          width={width}
          height={chartHeight}
          className="absolute inset-0 overflow-visible"
        >
          {kind === 'line' ? (
            <LinePlot series={series} width={width} trend={trend} hold={hold?.kind === 'point' ? hold.point : null} onCard={onCard} />
          ) : (
            <CandlePlot candles={candles} width={width} hold={hold?.kind === 'candle' ? hold.candle : null} />
          )}
        </svg>
      )}
    </div>
  );
}

function scale(low: number, high: number, pad: number) {
  const span = high - low;
  return (usd: number) => (span > 0 ? pad + (chartHeight - 2 * pad) * (1 - (usd - low) / span) : chartHeight / 2);
}

function LinePlot({
  series,
  width,
  trend,
  hold,
  onCard,
}: {
  series: PriceSeries;
  width: number;
  trend: 'up' | 'down';
  hold: LinePoint | null;
  onCard: boolean;
}) {
  const { points, open } = series;
  const prices = points.map((p) => p.usd);
  const y = scale(Math.min(...prices, open), Math.max(...prices, open), 6);
  const first = points[0].at;
  const span = points[points.length - 1].at - first;
  const x = (at: number) => (span > 0 ? ((at - first) / span) * width : width / 2);
  const d = points.map((p, i) => `${i ? 'L' : 'M'}${x(p.at).toFixed(1)} ${y(p.usd).toFixed(1)}`).join(' ');
  return (
    <>
      <line x1={0} x2={width} y1={y(open)} y2={y(open)} stroke="var(--color-ink-2)" strokeWidth={1} strokeDasharray="2 4" />
      <path d={d} fill="none" stroke={trendStroke[trend]} strokeWidth={3} strokeLinejoin="round" strokeLinecap="round" />
      {hold && (
        <>
          <rect x={x(hold.at)} y={0} width={1} height={chartHeight} fill="var(--color-ink-2)" />
          <circle
            cx={x(hold.at)}
            cy={y(hold.usd)}
            r={6}
            fill={trendStroke[trend]}
            stroke={onCard ? 'var(--color-surface)' : 'var(--color-canvas)'}
            strokeWidth={2}
          />
        </>
      )}
    </>
  );
}

function CandlePlot({ candles, width, hold }: { candles: Candle[]; width: number; hold: Candle | null }) {
  const y = scale(Math.min(...candles.map((c) => c.low)), Math.max(...candles.map((c) => c.high)), 4);
  const step = width / candles.length;
  const body = step * candleBodyShare;
  const x = (i: number) => (i + 0.5) * step;
  const held = hold ? candles.findIndex((c) => c.start === hold.start) : -1;
  return (
    <>
      {held >= 0 && <rect x={x(held)} y={0} width={1} height={chartHeight} fill="var(--color-ink-2)" />}
      {candles.map((c, i) => {
        const color = trendStroke[trendOf(c.close - c.open)];
        const top = y(Math.max(c.open, c.close));
        return (
          <g key={c.start} fill={color}>
            <rect x={x(i) - 0.75} y={y(c.high)} width={1.5} height={Math.max(1, y(c.low) - y(c.high))} />
            <rect
              x={x(i) - body / 2}
              y={top}
              width={body}
              height={Math.max(2, y(Math.min(c.open, c.close)) - top)}
              rx={1}
            />
          </g>
        );
      })}
    </>
  );
}

/** The price view with the price of the network and the history of the server. */
function PriceDetail({ onCard = false }: { onCard?: boolean }) {
  const [period, setPeriod] = useState<ChartPeriod>(defaultPeriod);
  const [kind, setKind] = useChartKind();
  const { price } = usePrice();
  const history = usePriceHistory(period);
  const series = history.data ? priceSeries(history.data) : undefined;
  return (
    <PriceView
      price={price && price.usd > 0 ? price.usd : null}
      series={series}
      period={period}
      onPeriod={setPeriod}
      kind={kind}
      onKind={setKind}
      onCard={onCard}
    />
  );
}

const panelTitle = 'eCash (ECX)';

/** The price panel at the right of a desktop page. */
export function PricePanel() {
  return (
    <section aria-label={panelTitle} className="flex flex-col gap-6 rounded-[20px] bg-surface p-6">
      <h2 className="text-[22px] leading-[1.25] font-medium">{panelTitle}</h2>
      <PriceDetail onCard />
    </section>
  );
}

/** The price panel in the column at the right of a desktop page. */
export function PriceColumn() {
  return (
    <aside className="flex max-h-full w-[calc(clamp(384px,calc((100%-40px)/3),480px)+24px)] shrink-0 flex-col self-start overflow-y-auto pr-6 pb-6"
    >
      <PricePanel />
    </aside>
  );
}

/** The price page: over the whole screen of a phone, as the panel on a desktop. Public mode only. */
export function PricePage() {
  const phone = usePhone();
  const back = useBack();
  if (!publicMode) {
    return null;
  }
  if (!phone) {
    return (
      <div className="w-full max-w-[480px]">
        <PricePanel />
      </div>
    );
  }
  return (
    <div className="flex flex-col gap-7">
      <div className="flex items-center gap-3">
        <RoundButton icon="chevronLeft" label="Back" onClick={back} />
        <h1 className="text-[17px] leading-[1.25] font-medium">{panelTitle}</h1>
      </div>
      <PriceDetail />
    </div>
  );
}
