'use client';

import { useEffect, useRef, useState } from 'react';
import { CaretDownIcon, SearchIcon } from '@/components/icons';
import { cx } from '@/components/ui';
import { filterTargetItems, type TargetItem } from '@/lib/mining';

/** The "Mine to" picker: a button that opens a searchable list of targets in sections. */
export function TargetPicker({
  items,
  value,
  onChange,
}: {
  items: TargetItem[];
  value: string;
  onChange: (value: string) => void;
}) {
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState('');
  const ref = useRef<HTMLDivElement>(null);
  const current = items.find((item) => item.value === value);
  const shown = filterTargetItems(items, query);
  const sections = [...new Set(shown.map((item) => item.section))];

  useEffect(() => {
    if (!open) {
      return;
    }
    const onDown = (e: MouseEvent) => {
      if (!ref.current?.contains(e.target as Node)) {
        setOpen(false);
      }
    };
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false);
    document.addEventListener('mousedown', onDown);
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('mousedown', onDown);
      document.removeEventListener('keydown', onKey);
    };
  }, [open]);

  return (
    <div ref={ref} className="relative">
      <button
        type="button"
        aria-haspopup="listbox"
        aria-expanded={open}
        aria-label="Mine to"
        onClick={() => {
          setQuery('');
          setOpen(!open);
        }}
        className="flex h-10 w-full items-center gap-2 rounded-control bg-sunken px-4 text-left text-[14px]"
      >
        <span className="min-w-0 flex-1 truncate">{current?.label ?? ''}</span>
        <CaretDownIcon size={12} className="shrink-0 text-ink-2" />
      </button>
      {open && (
        <div className="absolute top-full right-0 z-30 mt-1 flex max-h-[min(480px,calc(100dvh-8rem))] w-full sm:w-[480px] flex-col overflow-hidden rounded-card border border-line bg-surface shadow-[0_4px_16px_rgba(0,0,0,0.08)]">
          <div className="flex items-center gap-2 border-b border-line px-3">
            <SearchIcon size={14} className="shrink-0 text-ink-2" />
            <input
              // biome-ignore lint/a11y/noAutofocus: the list opens for a search
              autoFocus
              aria-label="Search pools"
              placeholder="Search pools"
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              className="h-10 min-w-0 flex-1 bg-transparent text-[16px] outline-none sm:text-[13px]"
              autoComplete="off"
              spellCheck={false}
            />
          </div>
          <div role="listbox" aria-label="Targets" className="min-h-0 flex-1 overflow-y-auto py-1">
            {shown.length === 0 && <div className="px-3 py-3 text-[13px] text-ink-2">No pool found</div>}
            {sections.map((section) => (
              <div key={section} className="flex flex-col">
                <div className="px-3 pt-2 pb-1 text-[12px] font-semibold text-ink-2">{section}</div>
                {shown
                  .filter((item) => item.section === section)
                  .map((item) => (
                    <button
                      key={item.value}
                      type="button"
                      role="option"
                      aria-selected={item.value === value}
                      onClick={() => {
                        setOpen(false);
                        onChange(item.value);
                      }}
                      className={cx(
                        'flex w-full items-start gap-3 px-3 py-2 text-left hover:bg-canvas',
                        item.value === value && 'bg-sunken',
                      )}
                    >
                      <span className="flex min-w-0 flex-1 flex-col gap-0.5">
                        <span className="truncate text-[13px] font-semibold">{item.label}</span>
                        <span className="text-[12px] text-ink-2">{item.subtitle}</span>
                      </span>
                      {item.trailing.length > 0 && (
                        <span className="flex shrink-0 flex-col items-end gap-0.5 text-[12px] text-ink-2">
                          {item.trailing.map((t) => (
                            <span key={t} className="whitespace-nowrap">
                              {t}
                            </span>
                          ))}
                        </span>
                      )}
                    </button>
                  ))}
              </div>
            ))}
          </div>
        </div>
      )}
    </div>
  );
}
