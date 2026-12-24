'use client';

import { useEffect, useRef, useState, type PointerEvent } from 'react';
import { Button, cx } from '@/components/ui';

/** The keys of the board: printable ASCII from ! to z, 90 characters. */
export const entropyKeyboardChars =
  '!"#$%&\'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz';

/** How often a key repeats while the pointer rests on it, in ms. */
export const entropyKeyRepeatMs = 50;

function randomBelow(n: number): number {
  const limit = Math.floor(0x100000000 / n) * n;
  const buf = new Uint32Array(1);
  for (;;) {
    crypto.getRandomValues(buf);
    if (buf[0] < limit) {
      return buf[0] % n;
    }
  }
}

/** A Fisher-Yates shuffle that reads the OS CSPRNG. */
export function shuffledKeys(): string[] {
  const keys = Array.from(entropyKeyboardChars);
  for (let i = keys.length - 1; i > 0; i--) {
    const j = randomBelow(i + 1);
    [keys[i], keys[j]] = [keys[j], keys[i]];
  }
  return keys;
}

/**
 * Turns pointer movement into text. The pointer types the key it passes over,
 * and that key repeats while the pointer rests on it.
 */
export function EntropyKeyboard({
  onType,
  caption,
  layout,
  onShuffle,
}: {
  onType: (char: string) => void;
  caption: string;
  layout: string[];
  onShuffle: () => void;
}) {
  const [hovered, setHovered] = useState<string | null>(null);
  const held = useRef<string | null>(null);
  const timer = useRef<ReturnType<typeof setInterval> | null>(null);
  const type = useRef(onType);
  type.current = onType;

  const stop = () => {
    if (timer.current) {
      clearInterval(timer.current);
      timer.current = null;
    }
    held.current = null;
    setHovered(null);
  };

  useEffect(
    () => () => {
      if (timer.current) {
        clearInterval(timer.current);
      }
    },
    [],
  );

  const move = (e: PointerEvent) => {
    const el = document.elementFromPoint(e.clientX, e.clientY) as HTMLElement | null;
    const key = el?.closest<HTMLElement>('[data-entropy-key]')?.dataset.entropyKey;
    if (!key || !e.currentTarget.contains(el)) {
      stop();
      return;
    }
    if (key !== held.current) {
      held.current = key;
      setHovered(key);
    }
    type.current(key);
    timer.current ??= setInterval(() => {
      if (held.current) {
        type.current(held.current);
      }
    }, entropyKeyRepeatMs);
  };

  return (
    <div className="relative rounded-card border border-line bg-chip p-2">
      <div className="absolute top-2 right-2 hidden lg:block">
        <Button variant="secondary" className="h-7 px-3 text-[12px]" onClick={onShuffle}>
          Shuffle
        </Button>
      </div>
      <div
        data-testid="mouse-entropy-pad"
        className="mx-auto grid max-w-[476px] touch-none grid-cols-10 gap-1 select-none"
        onPointerMove={move}
        onPointerDown={move}
        onPointerLeave={stop}
        onPointerUp={(e) => e.pointerType !== 'mouse' && stop()}
        onPointerCancel={stop}
      >
        {layout.map((char) => (
          <div
            key={char}
            data-entropy-key={char}
            className={cx(
              'flex aspect-square items-center justify-center rounded-small font-mono text-[13px]',
              char === hovered ? 'bg-accent text-surface' : 'bg-surface',
            )}
          >
            {char}
          </div>
        ))}
      </div>
      <div className="mt-1.5 text-[12px] text-ink-2">{caption}</div>
    </div>
  );
}
