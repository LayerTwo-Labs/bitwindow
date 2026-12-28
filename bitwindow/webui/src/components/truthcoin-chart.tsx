'use client';

import type { PointerEvent } from 'react';
import { Empty } from '@/components/modern/parts';
import { chartBounds, type PricePoint } from '@/lib/truthcoin';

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

/** The price line of one outcome, with no axis, grid or fill. The point under the pointer goes to onHover. */
export function PriceChart({
  points,
  color,
  height = 180,
  onHover,
}: {
  points: PricePoint[];
  color: string;
  height?: number;
  onHover: (point: PricePoint | null) => void;
}) {
  if (points.length < 2) {
    return (
      <div style={{ height }} className="flex items-center justify-center">
        <Empty>The chart fills as the price moves</Empty>
      </div>
    );
  }
  const [low, high] = chartBounds(points);
  const first = points[0].at;
  const span = Math.max(1, points[points.length - 1].at - first);
  const x = (p: PricePoint) => ((p.at - first) / span) * 100;
  const y = (p: PricePoint) => 100 - ((Math.min(Math.max(p.price, low), high) - low) / (high - low)) * 100;
  const line = points.map((p) => `${x(p)},${y(p)}`).join(' ');
  const move = (e: PointerEvent<SVGSVGElement>) => {
    const box = e.currentTarget.getBoundingClientRect();
    onHover(points[indexAt(points, (e.clientX - box.left) / Math.max(1, box.width))]);
  };
  return (
    <svg
      role="img"
      aria-label="Price chart"
      viewBox="0 0 100 100"
      preserveAspectRatio="none"
      style={{ height }}
      className="w-full touch-none overflow-visible"
      onPointerMove={move}
      onPointerDown={move}
      onPointerLeave={() => onHover(null)}
      onPointerUp={(e) => e.pointerType !== 'mouse' && onHover(null)}
    >
      <polyline points={line} fill="none" stroke={color} strokeWidth="2" strokeLinejoin="round" vectorEffect="non-scaling-stroke" />
    </svg>
  );
}
