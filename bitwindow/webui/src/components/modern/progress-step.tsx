import { Icon } from '@/components/modern/icon';
import { Spinner } from '@/components/modern/parts';
import { cx } from '@/components/ui';
import { compactDuration } from '@/lib/network';

/** The time a finished step took, such as "850ms", "4.200s" or "1m05s". */
export function stepTime(ms: number): string {
  if (ms >= 60_000) {
    return compactDuration(ms / 1000);
  }
  if (ms >= 1000) {
    return `${Math.floor(ms / 1000)}.${`${Math.floor(ms % 1000)}`.padStart(3, '0')}s`;
  }
  return `${Math.floor(ms)}ms`;
}

/** One step of a long action: a mark for its state, its name, and the time it took. */
export function ProgressStep({
  name,
  active,
  done,
  failed = false,
  ms,
}: {
  name: string;
  active: boolean;
  done: boolean;
  failed?: boolean;
  /** The time the step took, once it ended. */
  ms: number | null;
}) {
  const ended = done || failed;
  return (
    <div className="flex items-center gap-3 py-2.5">
      <span className="flex size-5 shrink-0 items-center justify-center">
        {active ? (
          <Spinner size={18} />
        ) : ended ? (
          <span className={failed ? 'text-negative' : 'text-positive'}>
            <Icon name={failed ? 'circleX' : 'circleCheck'} size={20} />
          </span>
        ) : (
          <span className="text-ink-2">
            <Icon name="circle" size={20} />
          </span>
        )}
      </span>
      <span
        className={cx(
          'line-clamp-2 min-w-0 flex-1 text-[16px] leading-[1.25] break-words',
          failed ? 'text-negative' : active || done ? 'text-ink' : 'text-ink-2',
        )}
      >
        {name}
      </span>
      {ended && ms !== null && <span className="shrink-0 text-[14px] leading-[1.25] text-ink-2">{stepTime(ms)}</span>}
    </div>
  );
}
