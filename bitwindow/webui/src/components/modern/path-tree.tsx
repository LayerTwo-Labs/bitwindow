import { useState } from 'react';
import { cx } from '@/components/ui';
import { type PathEntry, pathTreeLines } from '@/lib/path-tree';

/** A list of paths as a tree of folders, in grey monospace text. A click on a folder folds its children; a hover shows − or +. */
export function PathTree({ entries }: { entries: PathEntry[] }) {
  const [collapsed, setCollapsed] = useState<ReadonlySet<string>>(new Set());
  const toggle = (key: string) =>
    setCollapsed((old) => {
      const next = new Set(old);
      if (!next.delete(key)) {
        next.add(key);
      }
      return next;
    });
  return (
    <ul aria-label="Paths" className="flex flex-col font-[family-name:var(--font-ibm-plex-mono)] text-[12px] leading-[1.4] text-ink-2">
      {pathTreeLines(entries, collapsed).map((line) => {
        const text = <span className="min-w-0 flex-1 break-words whitespace-pre-wrap">{line.text}</span>;
        return (
          <li key={line.key} className="py-px">
            {line.hasChildren ? (
              <button
                type="button"
                aria-expanded={!collapsed.has(line.key)}
                onClick={() => toggle(line.key)}
                className="group flex w-full text-left"
              >
                <span
                  aria-hidden="true"
                  className={cx(
                    'w-3.5 shrink-0 opacity-0 group-hover:opacity-100',
                    collapsed.has(line.key) ? "before:content-['+']" : "before:content-['−']",
                  )}
                />
                {text}
              </button>
            ) : (
              <div className="flex pl-3.5">{text}</div>
            )}
          </li>
        );
      })}
    </ul>
  );
}
