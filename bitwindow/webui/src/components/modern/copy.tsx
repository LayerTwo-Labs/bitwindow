'use client';

import { useState } from 'react';
import { FieldButton } from '@/components/modern/field';
import { CardError } from '@/components/modern/parts';
import { copyText, cx } from '@/components/ui';

/** Copies a text to the clipboard, and keeps the error of the last try. */
export function useCopy(): { copy: (text: string) => void; error: string | null } {
  const [error, setError] = useState<string | null>(null);
  const copy = (text: string) => {
    setError(null);
    copyText(text).catch((err: unknown) => setError(`Could not copy: ${err instanceof Error ? err.message : String(err)}`));
  };
  return { copy, error };
}

const clamp = { 1: 'line-clamp-1', 2: 'line-clamp-2', 4: 'line-clamp-4', 12: 'line-clamp-12' } as const;

/** A name over its value, with a copy button at the end. A tap copies the value. An empty value dims the row. */
export function CopyRow({
  label,
  value,
  short,
  lines = 1,
}: {
  label: string;
  value: string;
  /** Shows in place of value, for a long value. */
  short?: string;
  lines?: keyof typeof clamp;
}) {
  const { copy, error } = useCopy();
  const empty = value === '';
  return (
    <div>
      <div className="flex items-center gap-3 py-2">
        <button
          type="button"
          disabled={empty}
          onClick={() => copy(value)}
          className="flex min-w-0 flex-1 flex-col gap-0.5 rounded-[12px] text-left enabled:hover:bg-ink/[0.03]"
        >
          <span className="text-[16px] leading-[1.25]">{label}</span>
          <span className={cx('text-[14px] leading-[1.25] break-all text-ink-2', clamp[lines])}>
            {empty ? '—' : (short ?? value)}
          </span>
        </button>
        <span className={cx(empty && 'invisible')}>
          <FieldButton icon="copy" label={`Copy ${label}`} onClick={() => copy(value)} />
        </span>
      </div>
      <CardError error={error} />
    </div>
  );
}
