'use client';

import { cx } from '@/components/ui';
import { type AnsiSpan, parseAnsi } from '@/lib/logs';

const ansiClass: Record<string, string> = {
  red: 'text-negative',
  green: 'text-positive',
  yellow: 'text-accent',
  blue: 'text-info',
  cyan: 'text-info',
};

function spanClass(span: AnsiSpan): string | undefined {
  return cx(span.color ? ansiClass[span.color] : undefined, span.bold && 'font-medium') || undefined;
}

/** A log message with its ANSI colours over the grey line of its time and source. stderr shows the message in red. */
export function LogRow({ message, detail, stderr = false }: { message: string; detail: string; stderr?: boolean }) {
  return (
    <div className="flex flex-col gap-0.5 py-2">
      <div className={cx('text-[16px] leading-[1.35] break-words whitespace-pre-wrap', stderr ? 'text-negative' : 'text-ink')}>
        {parseAnsi(message).map((span, i) => (
          // biome-ignore lint/suspicious/noArrayIndexKey: the spans of one line keep their order.
          <span key={i} className={spanClass(span)}>
            {span.text}
          </span>
        ))}
      </div>
      {detail && <div className="text-[14px] leading-[1.25] whitespace-pre-wrap text-ink-2">{detail}</div>}
    </div>
  );
}
