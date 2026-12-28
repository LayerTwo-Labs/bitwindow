'use client';

import { type ReactNode, useEffect, useId, useRef, useState } from 'react';
import { useMoney } from '@/components/news-parts';
import type { DecodeTransactionResponse } from '@/gen/walletmanager/v1/walletmanager_pb';
import { decodedFeeRateText, decodedFeeText, inputAmountText } from '@/lib/explorer';
import {
  type DiagramHover,
  curvePath,
  diagramAddress,
  diagramHeight,
  diagramHit,
  diagramMaxLines,
  inputCurve,
  knot,
  opReturnText,
  outputCurve,
  strokeWidth,
} from '@/lib/tx-diagram';

function useWidth<T extends HTMLElement>(): [React.RefObject<T | null>, number] {
  const ref = useRef<T>(null);
  const [width, setWidth] = useState(0);
  useEffect(() => {
    const el = ref.current;
    if (!el) {
      return;
    }
    const measure = () => setWidth(el.getBoundingClientRect().width);
    measure();
    const seen = new ResizeObserver(measure);
    seen.observe(el);
    return () => seen.disconnect();
  }, []);
  return [ref, width];
}

function Tip({ title, lines }: { title: string; lines: ReactNode[] }) {
  return (
    <div className="flex flex-col gap-0.5">
      <div className="pb-0.5 text-[12px] font-semibold">{title}</div>
      {lines.map((line, i) => (
        // biome-ignore lint/suspicious/noArrayIndexKey: the lines never move.
        <div key={i} className="line-clamp-3 text-[12px] text-ink-2">
          {line}
        </div>
      ))}
    </div>
  );
}

/** The inputs of a transaction flow into a knot and out to its outputs, each line as wide as its amount. */
export function TransactionDiagram({ tx }: { tx: DecodeTransactionResponse }) {
  const { coin, ticker } = useMoney();
  const gradient = useId();
  const [box, width] = useWidth<HTMLDivElement>();
  const [hover, setHover] = useState<{ part: DiagramHover; x: number; y: number } | null>(null);
  const inputs = tx.inputs.slice(0, diagramMaxLines);
  const outputs = tx.outputs.slice(0, diagramMaxLines);
  const total = Number(tx.totalInputSats);
  const fee = Number(tx.feeSats);
  const height = diagramHeight;
  const k = knot(width, height);
  const alpha = (on: boolean, hot: number, cold: number) => (on ? hot : cold);
  const part = hover?.part;
  const mono = 'font-mono';

  const tip = (): ReactNode => {
    if (part?.kind === 'input' && tx.inputs[part.index]) {
      const input = tx.inputs[part.index];
      return (
        <Tip
          title={`Input #${part.index + 1}`}
          lines={
            input.isCoinbase
              ? ['Coinbase (newly minted)']
              : [
                  `Value: ${inputAmountText(input, coin)}`,
                  <span key="a" className={mono}>{`Address: ${diagramAddress(input.address)}`}</span>,
                  <span key="f" className={mono}>{`From: ${input.prevTxid.slice(0, 8)}...  :${input.prevVout}`}</span>,
                ]
          }
        />
      );
    }
    if (part?.kind === 'output' && tx.outputs[part.index]) {
      const output = tx.outputs[part.index];
      if (output.scriptType === 'nulldata') {
        return (
          <Tip
            title={`Output #${part.index + 1}`}
            lines={[
              'OP_RETURN (data carrier)',
              ...(output.scriptPubkeyHex.length > 4 ? [opReturnText(output.scriptPubkeyHex)] : []),
            ]}
          />
        );
      }
      const owner = output.isMine ? (output.isChange ? 'Your change' : 'Your wallet') : null;
      return (
        <Tip
          title={`Output #${part.index + 1}`}
          lines={[
            `Value: ${coin(output.valueSats)}`,
            <span key="a" className={mono}>{`Address: ${diagramAddress(output.address)}`}</span>,
            ...(owner ? [<span key="o" className="text-ink">{owner}</span>] : []),
            `Type: ${output.scriptType}`,
          ]}
        />
      );
    }
    if (part?.kind === 'fee') {
      return (
        <Tip
          title="Transaction Fee"
          lines={[
            `Fee: ${decodedFeeText(tx, coin)}`,
            `Rate: ${decodedFeeRateText(tx, `${ticker.subunitSingular}/vB`)}`,
            `Size: ${tx.vsizeVbytes} vB`,
          ]}
        />
      );
    }
    return null;
  };

  const move = (e: React.PointerEvent<SVGSVGElement>) => {
    const r = e.currentTarget.getBoundingClientRect();
    const hit = diagramHit(
      e.clientX - r.left,
      e.clientY - r.top,
      width,
      height,
      inputs.map((i) => Number(i.valueSats)),
      outputs.map((o) => Number(o.valueSats)),
      total,
    );
    setHover(hit ? { part: hit, x: e.clientX, y: e.clientY } : null);
  };

  const arrow = (x: number, y: number, dir: 1 | -1) =>
    `M ${x - 8 * dir} ${y - 6} L ${x} ${y} L ${x - 8 * dir} ${y + 6} Z`;

  return (
    <div ref={box} className="relative text-accent" style={{ height }}>
      {width > 0 && (
        <svg
          role="img"
          aria-label="Transaction diagram"
          width={width}
          height={height}
          onPointerMove={move}
          onPointerLeave={() => setHover(null)}
        >
          <defs>
            {[false, true].map((on) => (
              <linearGradient key={`in${on}`} id={`${gradient}in${on}`} gradientUnits="userSpaceOnUse" x1={0} x2={k.left} y1={0} y2={0}>
                <stop offset="0" stopColor="currentColor" stopOpacity={alpha(on, 0.9, 0.4)} />
                <stop offset="1" stopColor="currentColor" stopOpacity={alpha(on, 1, 0.7)} />
              </linearGradient>
            ))}
            {[false, true].map((on) => (
              <linearGradient
                key={`out${on}`}
                id={`${gradient}out${on}`}
                gradientUnits="userSpaceOnUse"
                x1={k.right}
                x2={width}
                y1={0}
                y2={0}
              >
                <stop offset="0" stopColor="currentColor" stopOpacity={alpha(on, 1, 0.7)} />
                <stop offset="1" stopColor="currentColor" stopOpacity={alpha(on, 0.9, 0.4)} />
              </linearGradient>
            ))}
          </defs>
          {inputs.map((input, i) => {
            const on = part?.kind === 'input' && part.index === i;
            const c = inputCurve(i, inputs.length, width, height);
            return (
              <g key={`i${input.index}`}>
                <path
                  d={curvePath(c)}
                  fill="none"
                  stroke={`url(#${gradient}in${on})`}
                  strokeWidth={strokeWidth(Number(input.valueSats), total)}
                  strokeLinecap="round"
                  strokeLinejoin="round"
                />
                {on && <path d={arrow(c.x0 + 16, c.y0, 1)} fill="currentColor" />}
              </g>
            );
          })}
          <rect
            x={k.left}
            y={k.top}
            width={k.right - k.left}
            height={k.bottom - k.top}
            fill="currentColor"
            fillOpacity={part?.kind === 'fee' ? 0.9 : 0.6}
          />
          {outputs.map((output, i) => {
            const on = part?.kind === 'output' && part.index === i;
            const c = outputCurve(i, outputs.length, width, height);
            return (
              <g key={`o${output.index}`}>
                <path
                  d={curvePath(c)}
                  fill="none"
                  stroke={`url(#${gradient}out${on})`}
                  strokeWidth={strokeWidth(Number(output.valueSats), total)}
                  strokeLinecap="round"
                  strokeLinejoin="round"
                />
                {on && <path d={arrow(c.x3, c.y3, 1)} fill="currentColor" />}
              </g>
            );
          })}
          {fee > 0 && (
            <>
              <path
                d={`M ${k.cx} ${k.bottom} L ${k.cx} ${k.bottom + 20}`}
                stroke="currentColor"
                strokeOpacity={part?.kind === 'fee' ? 1 : 0.5}
                strokeWidth={Math.min(8, Math.max(2, strokeWidth(fee, total)))}
                strokeLinecap="round"
              />
              <circle cx={k.cx} cy={k.bottom + 24} r={4} fill="currentColor" fillOpacity={part?.kind === 'fee' ? 1 : 0.4} />
            </>
          )}
        </svg>
      )}
      {hover && (
        <div
          role="tooltip"
          style={{ left: hover.x + 15, top: hover.y + 15 }}
          className="pointer-events-none fixed z-50 max-w-[250px] rounded-[6px] border border-line bg-canvas p-3 text-ink shadow-[0_2px_8px_rgba(0,0,0,0.18)]"
        >
          {tip()}
        </div>
      )}
    </div>
  );
}
