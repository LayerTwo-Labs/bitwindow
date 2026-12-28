import { type PathEntry, pathTreeLines } from '@/lib/path-tree';

/** A list of paths as a tree of folders, in grey monospace text. */
export function PathTree({ entries }: { entries: PathEntry[] }) {
  return (
    <ul aria-label="Paths" className="flex flex-col font-[family-name:var(--font-ibm-plex-mono)] text-[12px] leading-[1.4] text-ink-2">
      {pathTreeLines(entries).map((line) => (
        <li key={line.key} className="py-px pl-3.5 break-words whitespace-pre-wrap">
          {line.text}
        </li>
      ))}
    </ul>
  );
}
