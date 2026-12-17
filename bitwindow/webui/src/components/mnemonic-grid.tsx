'use client';

import { useRef, type KeyboardEvent } from 'react';
import { usePhone } from '@/lib/phone';

/**
 * A numbered BIP39 phrase. Words read down each column, so word N keeps its
 * place at every column count. With fields, each cell is an input.
 */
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
  const columns = phone ? 2 : 3;
  const rows = Math.ceil(count / columns);
  const numberWidth = `${String(count).length + 1}ch`;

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
    <div
      className="grid grid-flow-col gap-x-4 gap-y-2"
      style={{
        gridTemplateColumns: `repeat(${columns}, minmax(0, 1fr))`,
        gridTemplateRows: `repeat(${rows}, auto)`,
      }}
    >
      {Array.from({ length: count }, (_, n) => n).map((i) => (
        <div key={`cell-${i}`} className="flex min-w-0 items-center gap-2">
          <span className="shrink-0 text-right text-[13px] text-ink-2" style={{ width: numberWidth }}>
            {i + 1}.
          </span>
          {fields ? (
            <input
              ref={(el) => {
                inputs.current[i] = el;
              }}
              aria-label={`${label} ${i + 1}`}
              className="h-8 min-w-0 flex-1 rounded-control bg-sunken px-2.5 text-[16px] sm:text-[13px] text-ink outline-none focus:outline-2 focus:outline-offset-1 focus:outline-accent/60"
              autoComplete="off"
              autoCapitalize="none"
              autoCorrect="off"
              spellCheck={false}
              value={fields[i]}
              onChange={(e) => onChange?.(i, e.target.value)}
              onKeyDown={(e) => advance(e, i)}
            />
          ) : (
            <span
              data-testid="mnemonic-word"
              className="min-w-0 flex-1 truncate rounded-control border border-line bg-surface px-2.5 py-1.5 text-[13px]"
            >
              {words[i]}
            </span>
          )}
        </div>
      ))}
    </div>
  );
}
