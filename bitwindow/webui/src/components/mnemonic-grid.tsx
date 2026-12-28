'use client';

import { type KeyboardEvent, useRef } from 'react';
import { usePhone } from '@/lib/phone';

/** A numbered BIP39 phrase. Words read along each row. With fields, each cell is an input. */
export function MnemonicGrid({
  words = [],
  fields,
  onChange,
  label = 'Word',
}: {
  words?: string[];
  fields?: string[];
  onChange?: (index: number, value: string) => void;
  label?: string;
}) {
  const phone = usePhone();
  const inputs = useRef<(HTMLInputElement | null)[]>([]);
  const count = fields?.length ?? words.length;
  if (count === 0) {
    return null;
  }

  const advance = (e: KeyboardEvent, index: number) => {
    if (e.key !== 'Enter') {
      return;
    }
    e.preventDefault();
    const next = inputs.current[index + 1];
    if (next) {
      next.focus();
    } else {
      inputs.current[index]?.blur();
    }
  };

  return (
    <div className="grid gap-2" style={{ gridTemplateColumns: `repeat(${phone ? 2 : 3}, minmax(0, 1fr))` }}>
      {Array.from({ length: count }, (_, n) => n).map((i) => (
        <div
          key={`cell-${i}`}
          className="flex min-h-11 min-w-0 items-center gap-2 rounded-[14px] bg-canvas px-3 py-1 text-[16px] leading-[1.25] focus-within:outline-2 focus-within:outline-offset-1 focus-within:outline-accent/60"
        >
          <span className="shrink-0 text-ink-2">{i + 1}</span>
          {fields ? (
            <input
              ref={(el) => {
                inputs.current[i] = el;
              }}
              aria-label={`${label} ${i + 1}`}
              className="min-w-0 flex-1 bg-transparent text-ink outline-none"
              autoComplete="off"
              autoCapitalize="none"
              autoCorrect="off"
              spellCheck={false}
              value={fields[i]}
              onChange={(e) => onChange?.(i, e.target.value)}
              onKeyDown={(e) => advance(e, i)}
            />
          ) : (
            <span data-testid="mnemonic-word" className="min-w-0 flex-1 truncate">
              {words[i]}
            </span>
          )}
        </div>
      ))}
    </div>
  );
}
