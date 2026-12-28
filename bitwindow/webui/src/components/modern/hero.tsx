'use client';

import type { ReactNode } from 'react';
import { FitText } from '@/components/modern/fit-text';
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
          <FitText text={shown} center className="font-medium [--fit:42px] sm:[--fit:48px]" />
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
