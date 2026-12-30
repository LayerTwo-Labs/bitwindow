'use client';

import { type ReactNode, useState } from 'react';
import { FitText } from '@/components/modern/fit-text';
import { Icon } from '@/components/modern/icon';
import { cx } from '@/components/ui';

/** The top of a Home page: the balance and its USD value, notes, and the round actions. A tap on the balance flips the two values. */
export function Hero({
  balance,
  placeholder = '-',
  loading = false,
  loadingText = 'Syncing wallet..',
  error,
  usd,
  notes = [],
  actions,
  footer,
}: {
  /** Null shows placeholder and no USD value. */
  balance: string | null;
  placeholder?: string;
  loading?: boolean;
  loadingText?: string;
  error?: string | null;
  /** The USD value of the balance, such as "$93.72". Null shows only the balance, with no flip. */
  usd?: string | null;
  /** The parts of the line under the balance, such as "0.0600,0000 ECX unconfirmed". */
  notes?: string[];
  actions: ReactNode;
  /** Shows under the round actions. */
  footer?: ReactNode;
}) {
  const [flipped, setFlipped] = useState(false);
  const shown = balance ?? (loading ? null : placeholder);
  const flip = balance !== null && usd ? { big: flipped ? usd : balance, small: flipped ? balance : usd } : null;
  const big = flip ? flip.big : shown;
  const lines = (
    <>
      <span className="flex h-[53px] w-full items-center justify-center sm:h-[60px]">
        {big === null ? (
          <span role="status" aria-label={loadingText} className="h-full w-2/3 max-w-[420px] animate-pulse rounded-[12px] bg-surface" />
        ) : (
          <FitText text={big} center className="font-medium [--fit:42px] sm:[--fit:48px]" />
        )}
      </span>
      <span className="mt-1.5 flex h-5 items-center justify-center gap-1.5 text-[16px] leading-[1.25] text-ink-2">
        {flip && (
          <>
            <span className="truncate">{flip.small}</span>
            <Icon name="arrowRightLeft" size={12} className="shrink-0 rotate-90" />
          </>
        )}
      </span>
    </>
  );
  return (
    <div className="flex flex-col pt-4 text-center">
      <div title={error ? `Could not read the balance: ${error}` : undefined} className="flex flex-col">
        {flip ? (
          <button type="button" aria-pressed={flipped} className="flex w-full flex-col" onClick={() => setFlipped(!flipped)}>
            {lines}
          </button>
        ) : (
          lines
        )}
      </div>
      {notes.length > 0 && (
        <div className={cx('mt-1 line-clamp-3 text-[14px] leading-[1.25] text-ink-2')}>{notes.join('  ·  ')}</div>
      )}
      <div className="mt-7">{actions}</div>
      <div className={footer ? 'mt-7' : 'mt-3'}>{footer}</div>
    </div>
  );
}
