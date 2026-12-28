'use client';

import { type ReactNode, useLayoutEffect, useRef, useState } from 'react';
import { cx } from '@/components/ui';

/** The top of a Home page: the balance, the balance in the other unit, notes, and the round actions. */
export function Hero({
  balance,
  placeholder = '-',
  loading = false,
  loadingText = 'Syncing wallet..',
  error,
  other,
  price,
  notes = [],
  actions,
  footer,
}: {
  /** Null shows placeholder and no other unit. */
  balance: string | null;
  placeholder?: string;
  loading?: boolean;
  loadingText?: string;
  error?: string | null;
  /** The balance in the other unit, such as "150 000 000 sats". */
  other?: string;
  /** Shows after the other unit, such as "ECX $18.21". */
  price?: string | null;
  /** The parts of the line under the balance, such as "0.0600,0000 ECX unconfirmed". */
  notes?: string[];
  actions: ReactNode;
  /** Shows under the round actions. */
  footer?: ReactNode;
}) {
  const shown = balance ?? (loading ? null : placeholder);
  return (
    <div className="flex flex-col pt-4 text-center">
      <div title={error ? `Could not read the balance: ${error}` : undefined} className="flex justify-center">
        {shown === null ? (
          <span role="status" aria-label={loadingText} className="h-[60px] w-2/3 max-w-[420px] animate-pulse rounded-[12px] bg-surface" />
        ) : (
          <FitText text={shown} />
        )}
      </div>
      <div className="mt-1.5 flex flex-wrap items-center justify-center text-[16px] leading-[1.25] text-ink-2">
        {balance !== null && other && <span>{other}</span>}
        {price && balance !== null && other && (
          <span aria-hidden className="px-1.5">
            ·
          </span>
        )}
        {price && <span>{price}</span>}
      </div>
      {notes.length > 0 && (
        <div className={cx('mt-1 line-clamp-3 text-[14px] leading-[1.25] text-ink-2')}>{notes.join('  ·  ')}</div>
      )}
      <div className="mt-7">{actions}</div>
      <div className={footer ? 'mt-7' : 'mt-3'}>{footer}</div>
    </div>
  );
}

/** The balance on one line. A line wider than its box shrinks to fit, so that the whole number shows. */
function FitText({ text }: { text: string }) {
  const box = useRef<HTMLDivElement>(null);
  const line = useRef<HTMLSpanElement>(null);
  const scaleRef = useRef(1);
  const [scale, setScale] = useState(1);
  useLayoutEffect(() => {
    const boxEl = box.current;
    const lineEl = line.current;
    if (!boxEl || !lineEl) {
      return;
    }
    const fit = () => {
      const natural = lineEl.scrollWidth / scaleRef.current;
      const next = natural > 0 ? Math.min(1, boxEl.clientWidth / natural) : 1;
      scaleRef.current = next;
      setScale(next);
    };
    fit();
    const seen = new ResizeObserver(fit);
    seen.observe(boxEl);
    return () => seen.disconnect();
  }, [text]);
  return (
    <div ref={box} className="flex w-full justify-center overflow-hidden">
      <span
        ref={line}
        className="leading-[1.25] font-medium whitespace-nowrap [--hero:42px] sm:[--hero:48px]"
        style={{ fontSize: `calc(var(--hero) * ${scale})` }}
      >
        {text}
      </span>
    </div>
  );
}
