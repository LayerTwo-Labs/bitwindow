'use client';

import { type PointerEvent, useId, useState } from 'react';
import { formatClock, formatDay } from '@/lib/format';
import { chartBounds, type PricePoint } from '@/lib/truthcoin';

const percent = (price: number) => `${Math.round(price * 100)}%`;

/** The newest point at or before the fraction of the time span. */
function indexAt(points: PricePoint[], fraction: number): number {
  const first = points[0].at;
  const span = Math.max(1, points[points.length - 1].at - first);
  const at = first + Math.min(Math.max(fraction, 0), 1) * span;
  let index = 0;
  for (let i = 0; i < points.length; i++) {
    if (points[i].at > at) {
      break;
    }
    index = i;
  }
  return index;
}

/** The price series of one outcome, with a crosshair under the pointer. */
export function PriceChart({
  points,
  color,
  formatPrice = percent,
  onHover,
}: {
  points: PricePoint[];
  color: string;
  formatPrice?: (price: number) => string;
  onHover?: (point: PricePoint | null) => void;
}) {
  const [hovered, setHovered] = useState<number | null>(null);
  const fillId = useId();
  if (points.length < 2) {
    return (
      <div className="flex h-[220px] items-center justify-center rounded-control bg-sunken text-[12px] text-ink-2">
        The chart fills as the price moves
      </div>
    );
  }
  const shown = hovered !== null && hovered < points.length ? hovered : null;
  const [low, high] = chartBounds(points);
  const first = points[0].at;
  const span = Math.max(1, points[points.length - 1].at - first);
  const x = (p: PricePoint) => ((p.at - first) / span) * 100;
  const y = (p: PricePoint) => 100 - ((Math.min(Math.max(p.price, low), high) - low) / (high - low)) * 100;
  const line = points.map((p) => `${x(p)},${y(p)}`).join(' ');
  const marked = points[shown ?? points.length - 1];
  const byDay = span > 36 * 3600_000;
  const move = (e: PointerEvent<SVGSVGElement>) => {
    const box = e.currentTarget.getBoundingClientRect();
    const index = indexAt(points, (e.clientX - box.left) / Math.max(1, box.width));
    setHovered(index);
    onHover?.(points[index]);
  };
  const leave = () => {
    setHovered(null);
    onHover?.(null);
  };
  return (
    <div className="flex flex-col gap-1">
      <div className="flex h-[198px] gap-2">
        <div className="relative min-w-0 flex-1">
          <svg
            role="img"
            aria-label="Price chart"
            viewBox="0 0 100 100"
            preserveAspectRatio="none"
            className="h-full w-full touch-none overflow-visible"
            onPointerMove={move}
            onPointerDown={move}
            onPointerLeave={leave}
            onPointerUp={(e) => e.pointerType !== 'mouse' && leave()}
          >
            <defs>
              <linearGradient id={fillId} x1="0" y1="0" x2="0" y2="1">
                <stop offset="0" stopColor={color} stopOpacity="0.22" />
                <stop offset="1" stopColor={color} stopOpacity="0" />
              </linearGradient>
            </defs>
            {[0, 1, 2, 3, 4].map((i) => (
              <line key={i} x1="0" x2="100" y1={i * 25} y2={i * 25} className="stroke-line" strokeWidth="1" vectorEffect="non-scaling-stroke" />
            ))}
            <polygon points={`0,100 ${line} 100,100`} fill={`url(#${fillId})`} />
            <polyline points={line} fill="none" stroke={color} strokeWidth="2" strokeLinejoin="round" vectorEffect="non-scaling-stroke" />
            {shown !== null && (
              <line
                x1={x(marked)}
                x2={x(marked)}
                y1="0"
                y2="100"
                className="stroke-ink-2"
                strokeOpacity="0.5"
                strokeWidth="1"
                vectorEffect="non-scaling-stroke"
              />
            )}
          </svg>
          <span
            className="pointer-events-none absolute size-[10px] -translate-x-1/2 -translate-y-1/2 rounded-full border-[1.5px] border-surface"
            style={{ left: `${x(marked)}%`, top: `${y(marked)}%`, background: color }}
          />
          {shown !== null && (
            <div
              className="pointer-events-none absolute top-0 -translate-x-1/2 rounded-small border border-line bg-surface px-2 py-1 text-[12px] whitespace-nowrap"
              style={{ left: `${Math.min(Math.max(x(marked), 15), 85)}%` }}
            >
              {`${formatPrice === percent ? `${(marked.price * 100).toFixed(1)}%` : formatPrice(marked.price)} · ${formatDay(new Date(marked.at))} ${formatClock(new Date(marked.at))}`}
            </div>
          )}
        </div>
        <div className="flex w-[36px] shrink-0 flex-col justify-between text-[12px] text-ink-2">
          {[0, 1, 2, 3, 4].map((i) => (
            <span key={i} className="-my-2">
              {formatPrice(high - ((high - low) * i) / 4)}
            </span>
          ))}
        </div>
      </div>
      <div className="flex justify-between pr-[44px] text-[12px] text-ink-2">
        {[0, 1, 2, 3].map((i) => {
          const at = new Date(first + (span * i) / 4);
          return <span key={i}>{byDay ? formatDay(at) : formatClock(at)}</span>;
        })}
      </div>
    </div>
  );
}

/** A small price line for a market card. Draws nothing under two points. */
export function Sparkline({ points, color }: { points: PricePoint[]; color: string }) {
  if (points.length < 2) {
    return null;
  }
  let first = points[0].at;
  let last = first;
  let low = points[0].price;
  let high = low;
  for (const p of points) {
    first = Math.min(first, p.at);
    last = Math.max(last, p.at);
    low = Math.min(low, p.price);
    high = Math.max(high, p.price);
  }
  const span = Math.max(1, last - first);
  const range = Math.max(0.02, high - low);
  const middle = (high + low) / 2;
  const line = points.map((p) => `${((p.at - first) / span) * 100},${50 - ((p.price - middle) / range) * 92}`).join(' ');
  return (
    <svg viewBox="0 0 100 100" preserveAspectRatio="none" className="h-full w-full overflow-visible" aria-hidden="true">
      <polyline points={line} fill="none" stroke={color} strokeWidth="1.5" strokeLinejoin="round" vectorEffect="non-scaling-stroke" />
    </svg>
  );
}
