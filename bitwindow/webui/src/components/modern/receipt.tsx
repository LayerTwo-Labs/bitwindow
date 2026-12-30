'use client';

import type { ReactNode } from 'react';
import { CopyAddress } from '@/components/modern/copy';
import { Icon, type ModernIconName } from '@/components/modern/icon';
import { type MenuItem, Panel } from '@/components/modern/page';
import { GroupTitle, plainError } from '@/components/modern/parts';
import { cx } from '@/components/ui';

const monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const pad = (n: number) => n.toString().padStart(2, '0');

/** "22 December 18:42", with the year when it is not the year of now. */
export function receiptTime(time: Date, now: Date = new Date()): string {
  const year = time.getFullYear() === now.getFullYear() ? '' : ` ${time.getFullYear()}`;
  return `${time.getDate()} ${monthNames[time.getMonth()]}${year} ${pad(time.getHours())}:${pad(time.getMinutes())}`;
}

/** waiting is a step that only time ends, such as a deposit that matures. */
export type ReceiptStepState = 'done' | 'current' | 'next' | 'failed' | 'waiting';

/** One step of the history of a receipt. */
export type ReceiptStep = {
  title: string;
  detail: string;
  state: ReceiptStepState;
  /** The done part of the step, from 0 to 1. Unset shows no bar. */
  progress?: number;
};

const stepIcons: Record<ReceiptStepState, ModernIconName | null> = {
  done: 'check',
  current: 'clock',
  failed: 'x',
  next: null,
  waiting: 'hourglass',
};

/** The steps of a receipt, as circles that a line joins. */
export function ReceiptHistory({ steps }: { steps: ReceiptStep[] }) {
  return (
    <ol aria-label="History" className="flex flex-col">
      {steps.map((step, i) => {
        const icon = stepIcons[step.state];
        const last = i === steps.length - 1;
        return (
          <li key={`${i}:${step.title}`} className="flex gap-3.5">
            <div className="flex flex-col items-center">
              <span
                className={cx(
                  'flex size-8 shrink-0 items-center justify-center rounded-full',
                  step.state === 'current'
                    ? 'bg-accent text-white'
                    : step.state === 'waiting'
                      ? 'border-[1.5px] border-line text-ink-2'
                      : 'bg-canvas text-ink',
                )}
              >
                {icon && <Icon name={icon} size={14} />}
              </span>
              {!last && <span className="min-h-4 w-0.5 flex-1 bg-line" />}
            </div>
            <div className={cx('flex min-w-0 flex-1 flex-col pt-1', !last && 'pb-5')}>
              <span className={cx('line-clamp-2 text-[16px] leading-[1.25]', step.state === 'next' && 'text-ink-2')}>
                {step.title}
              </span>
              {step.detail && <span className="line-clamp-3 text-[14px] leading-[1.25] text-ink-2">{step.detail}</span>}
              {step.progress !== undefined && (
                <span className="mt-2 h-1.5 overflow-hidden rounded-[4px] bg-sunken">
                  <span
                    className="block h-full rounded-[4px] bg-accent"
                    style={{ width: `${Math.round(Math.min(1, Math.max(0, step.progress)) * 100)}%` }}
                  />
                </span>
              )}
            </div>
          </li>
        );
      })}
    </ol>
  );
}

/** The receipt of one row: what it did in a large title, its details, its history and the main buttons. */
export function Receipt({
  onClose,
  onBack,
  menu,
  icon,
  accent = true,
  color,
  title,
  address,
  rows,
  steps = [],
  note,
  error,
  buttons,
  children,
}: {
  onClose: () => void;
  onBack?: () => void;
  menu?: MenuItem[];
  icon: ModernIconName;
  /** Fills the circle with the accent colour. False uses color. */
  accent?: boolean;
  /** A CSS colour for the circle, such as the colour of a sidechain. */
  color?: string;
  title: string;
  /** Shows under the title. A tap copies it. */
  address?: string | null;
  rows?: ReactNode;
  steps?: ReceiptStep[];
  /** Shows under the history. */
  note?: string | null;
  error?: string | null;
  buttons?: ReactNode;
  /** Shows at the end, such as Other Actions. */
  children?: ReactNode;
}) {
  return (
    <Panel title="" onClose={onClose} onBack={onBack} menu={menu} footer={buttons}>
      <div className="flex flex-col pt-1">
        <span
          style={color && !accent ? { backgroundColor: color } : undefined}
          className={cx('flex size-14 shrink-0 items-center justify-center rounded-full text-white', accent && 'bg-accent')}
        >
          <Icon name={icon} size={24} />
        </span>
        <h3 className="mt-5 line-clamp-4 text-[28px] leading-[1.25] break-words select-text">{title}</h3>
        {address && (
          <CopyAddress address={address} className="mt-2 text-left" />
        )}
        {rows && <div className="mt-4 flex flex-col">{rows}</div>}
        {steps.length > 0 && (
          <>
            <GroupTitle>History</GroupTitle>
            <div className="mt-2">
              <ReceiptHistory steps={steps} />
            </div>
          </>
        )}
        {note && <div className="mt-5 line-clamp-6 text-center text-[14px] leading-[1.25]">{note}</div>}
        {error && (
          <div role="alert" className="mt-3 line-clamp-8 text-[14px] leading-[1.25] break-words text-negative">
            {plainError(error)}
          </div>
        )}
        {children}
      </div>
    </Panel>
  );
}

/** The main buttons of a receipt, under each other. */
export function ReceiptButtons({ children }: { children: ReactNode }) {
  return <div className="flex flex-col gap-2">{children}</div>;
}
