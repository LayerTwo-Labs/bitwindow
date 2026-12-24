'use client';

import { type ReactNode, useEffect, useState } from 'react';
import { WarningIcon } from '@/components/icons';
import { copyText, cx } from '@/components/ui';

/** A row of tabs over the content of the selected tab. */
export function Tabs({
  tabs,
  leading,
  className,
}: {
  tabs: { label: string; content: ReactNode }[];
  leading?: ReactNode;
  className?: string;
}) {
  const [index, setIndex] = useState(0);
  const shown = Math.min(index, tabs.length - 1);
  return (
    <div className={cx('flex min-h-0 min-w-0 flex-col gap-3', className)}>
      <div className="flex shrink-0 flex-wrap items-center gap-x-4 gap-y-2 border-b border-line">
        {leading}
        <div role="tablist" className="flex min-w-0 gap-[22px] overflow-x-auto [scrollbar-width:none]">
          {tabs.map((t, i) => (
            <button
              key={t.label}
              type="button"
              role="tab"
              aria-selected={i === shown}
              onClick={() => setIndex(i)}
              className={cx('relative h-9 shrink-0 text-[13px] whitespace-nowrap', i === shown ? 'text-ink' : 'text-ink-2 hover:text-ink')}
            >
              {t.label}
              {i === shown && <span className="absolute right-0 bottom-0 left-0 h-[2px] rounded-full bg-accent/60" />}
            </button>
          ))}
        </div>
      </div>
      <div role="tabpanel" className="flex min-h-0 min-w-0 flex-1 flex-col">
        {tabs[shown]?.content}
      </div>
    </div>
  );
}

/** A value that copies itself on a click, and says so for a moment. */
export function CopyValue({ text, value, className }: { text: string; value: string; className?: string }) {
  const [copied, setCopied] = useState(false);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    if (!copied) {
      return;
    }
    const timer = setTimeout(() => setCopied(false), 1500);
    return () => clearTimeout(timer);
  }, [copied]);
  return (
    <button
      type="button"
      title={error ?? value}
      onClick={async (e) => {
        e.stopPropagation();
        try {
          await copyText(value);
          setError(null);
          setCopied(true);
        } catch (err) {
          setError(err instanceof Error ? err.message : String(err));
        }
      }}
      className={cx('max-w-full truncate text-left hover:text-accent', error && 'text-negative', className)}
    >
      {copied ? 'Copied' : text}
    </button>
  );
}

export function WarningAlert({ children }: { children: ReactNode }) {
  return (
    <div role="alert" className="flex items-start gap-2 rounded-control border border-accent/40 bg-accent-subtle px-3 py-2 text-[13px]">
      <WarningIcon size={16} className="mt-px shrink-0 text-accent" />
      <span className="min-w-0 break-words">{children}</span>
    </div>
  );
}

export const monoClass = 'font-[family-name:var(--font-ibm-plex-mono)]';
