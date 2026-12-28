import { cx } from '@/components/ui';

/** One bar of Bars. tip shows under the pointer. */
export type Bar = { value: number; tip: string };

/** items in at most count groups of about the same size, in order. */
export function barGroups<T>(items: readonly T[], count = 16): T[][] {
  const groups = Math.min(count, items.length);
  return Array.from({ length: groups }, (_, i) =>
    items.slice(Math.floor((i * items.length) / groups), Math.floor(((i + 1) * items.length) / groups)),
  );
}

/** Bars from the oldest to the newest value. The newest one is orange. */
export function Bars({ bars, height = 96, labels = [] }: { bars: readonly Bar[]; height?: number; labels?: readonly string[] }) {
  const most = bars.reduce((max, bar) => Math.max(max, bar.value), 0);
  return (
    <div className="flex flex-col">
      <div role="list" aria-label="Bars" className="flex items-end gap-1.5" style={{ height }}>
        {bars.map((bar, i) => (
          <div
            // biome-ignore lint/suspicious/noArrayIndexKey: the bars keep their order.
            key={i}
            role="listitem"
            title={bar.tip}
            className={cx('min-w-0 flex-1 rounded-[3px]', i === bars.length - 1 ? 'bg-accent' : 'bg-sunken')}
            style={{ height: most === 0 ? 2 : Math.max(2, (height * bar.value) / most) }}
          />
        ))}
      </div>
      {labels.length > 0 && (
        <div className="flex justify-between pt-2 text-[12px] text-ink-2">
          {labels.map((label, i) => (
            // biome-ignore lint/suspicious/noArrayIndexKey: two labels can hold the same text.
            <span key={i}>{label}</span>
          ))}
        </div>
      )}
    </div>
  );
}
