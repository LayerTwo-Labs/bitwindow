'use client';

import { useState } from 'react';
import { FieldButton } from '@/components/modern/field';
import { plainError } from '@/components/modern/parts';
import { copyText, cx } from '@/components/ui';

const clamp = { 1: 'line-clamp-1', 2: 'line-clamp-2', 4: 'line-clamp-4', 8: 'line-clamp-8', 12: 'line-clamp-12' } as const;

/** Copies text, and keeps the error of the last try. */
export function useCopy(): { copy: (text: string) => void; error: string | null } {
  const [error, setError] = useState<string | null>(null);
  const copy = (text: string) => {
    setError(null);
    copyText(text).catch((e: unknown) => setError(`Could not copy: ${e instanceof Error ? e.message : String(e)}`));
  };
  return { copy, error };
}

/** A name over its value, with a copy button at the end. A tap runs onClick, or copies the value. */
export function CopyRow({
  label,
  value,
  short,
  lines = 1,
  onClick,
}: {
  label: string;
  /** The text that the button copies. Null or empty dims the row. */
  value: string | null | undefined;
  /** Shows in place of value, for a long value. */
  short?: string;
  lines?: keyof typeof clamp;
  onClick?: () => void;
}) {
  const { copy, error } = useCopy();
  const text = value ?? '';
  const empty = text === '';
  const body = (
    <div className="flex min-w-0 flex-1 flex-col gap-0.5 text-left">
      <div className="text-[16px] leading-[1.25]">{label}</div>
      <div className={cx('text-[14px] leading-[1.25] break-all text-ink-2', clamp[lines])}>{empty ? '—' : (short ?? text)}</div>
      {error && (
        <div role="alert" className="text-[14px] leading-[1.25] text-negative">
          {plainError(error)}
        </div>
      )}
    </div>
  );
  return (
    <div className="flex items-center gap-3 rounded-[12px] py-2">
      {empty ? (
        body
      ) : (
        <button type="button" onClick={onClick ?? (() => copy(text))} className="flex min-w-0 flex-1 hover:opacity-80">
          {body}
        </button>
      )}
      <div className={cx(empty && 'invisible')}>
        <FieldButton icon="copy" label={`Copy ${label}`} onClick={() => copy(text)} />
      </div>
    </div>
  );
}

/** Text in the mono font, for a diagram or a long value. */
export function Mono({ children }: { children: string }) {
  return <pre className="font-mono text-[11px] leading-[1.5] break-all whitespace-pre-wrap select-text">{children}</pre>;
}
