'use client';

import { type ReactNode, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Panel } from '@/components/modern/page';
import { Button, Card, FormError, Link, Note, ValueRow } from '@/components/modern/parts';
import { cx } from '@/components/ui';

/** What stands for a value that is not known yet, so that its row keeps its place. */
export const noValue = '–';

/** Such as "1 market" or "3 markets". */
export function plural(count: number, one: string): string {
  return `${count} ${one}${count === 1 ? '' : 's'}`;
}

/** Only the digits of text, in groups of three with a comma, as in "1,200". */
export function countText(text: string): string {
  return text.replace(/\D/g, '').replace(/(\d)(?=(\d{3})+$)/g, '$1,');
}

/** A grey text that may wrap. */
export function GreyText({ children }: { children: ReactNode }) {
  return <p className="line-clamp-6 py-2 text-[14px] leading-[1.25] text-ink-2">{children}</p>;
}

/** A card that says why a list is empty, with one way forward. */
export function MessageCard({
  text,
  error = false,
  action,
  onAction,
}: {
  text: string;
  error?: boolean;
  /** Unset shows no link. */
  action?: string;
  onAction: () => void;
}) {
  return (
    <Card>
      <div className="flex flex-col items-center gap-2 py-4">
        <p
          role={error ? 'alert' : undefined}
          className={cx('line-clamp-6 text-center text-[16px] leading-[1.25]', error ? 'text-negative' : 'text-ink-2')}
        >
          {text}
        </p>
        {action !== undefined && <Link label={action} onClick={onAction} />}
      </div>
    </Card>
  );
}

/** The large count at the top of a form, such as "100 shares", with detail and Max under it. */
export function CountField({
  value,
  onChange,
  unit,
  detail,
  onMax,
  label = 'Count',
}: {
  /** The count as the user types it, such as "1,200". */
  value: string;
  onChange: (value: string) => void;
  /** The word after the count. */
  unit: string;
  detail: string;
  /** Null leaves out Max. */
  onMax?: (() => void) | null;
  label?: string;
}) {
  return (
    <div className="flex flex-col items-center gap-1.5 py-4">
      <div className="flex max-w-full items-baseline justify-center gap-2 text-[34px] leading-[1.25] font-medium">
        <span className="grid min-w-0">
          {/* The hidden copy gives the input the width of its text in the real font, with room for the caret. */}
          <span aria-hidden="true" className="invisible col-start-1 row-start-1 pr-1 whitespace-pre">
            {value || '0'}
          </span>
          <input
            aria-label={label}
            inputMode="numeric"
            autoComplete="off"
            placeholder="0"
            value={value}
            size={1}
            onChange={(e) => onChange(countText(e.target.value))}
            className="col-start-1 row-start-1 w-full min-w-0 bg-transparent p-0 text-center text-ink outline-none placeholder:text-ink-2"
          />
        </span>
        <span className="shrink-0">{unit}</span>
      </div>
      <div className="flex items-center justify-center gap-4 text-[16px]">
        <span className="min-w-0 text-ink-2">{detail}</span>
        {onMax && <Link label="Max" onClick={onMax} />}
      </div>
    </div>
  );
}

/** One answer of Choices: its name, and a grey line under it. */
export type Choice<T> = { value: T; label: string; detail?: string };

/** Answers in boxes beside each other. The selected box has a fill. */
export function Choices<T extends string | number>({
  choices,
  selected,
  onChange,
}: {
  choices: readonly Choice<T>[];
  selected: T | null;
  /** Null dims the boxes. */
  onChange: ((value: T) => void) | null;
}) {
  return (
    <div className={cx('flex gap-2', !onChange && 'opacity-45')}>
      {choices.map((choice) => {
        const on = choice.value === selected;
        return (
          <button
            key={choice.value}
            type="button"
            aria-pressed={on}
            disabled={!onChange}
            onClick={() => onChange?.(choice.value)}
            className={cx(
              'flex min-w-0 flex-1 flex-col items-start gap-0.5 rounded-[14px] border px-4 py-3.5 text-left',
              on ? 'border-canvas bg-canvas' : 'border-line hover:bg-ink/[0.03]',
            )}
          >
            <span className="max-w-full truncate text-[15px] leading-[1.25] font-medium">{choice.label}</span>
            {choice.detail && <span className="text-[14px] leading-[1.25] text-ink-2">{choice.detail}</span>}
          </button>
        );
      })}
    </div>
  );
}

const checkTrade = 'Check the trade before it goes to the chain.';

/**
 * The step before an action that moves money: its rows and a confirm button. A failed run shows its error and
 * keeps the step open.
 */
export function TradeConfirm({
  title,
  action,
  rows,
  note = checkTrade,
  warning,
  run,
  onBack,
}: {
  title: string;
  /** The word after "Confirm" on the button. */
  action: string;
  rows: readonly [string, string][];
  /** Null leaves out the note. */
  note?: string | null;
  warning?: string | null;
  /** Does the action. A throw shows its message above the button. */
  run: () => Promise<void>;
  onBack: () => void;
}) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const confirm = async () => {
    setBusy(true);
    setError(null);
    try {
      await run();
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };
  return (
    <Panel
      title={title}
      onClose={null}
      onBack={onBack}
      busy={busy}
      footer={
        <>
          <FormError error={warning} />
          <FormError error={error} />
          {note && (
            <div className="pb-2">
              <Note>{note}</Note>
            </div>
          )}
          <Button label={`Confirm ${action}`} loading={busy} onClick={() => void confirm()} />
        </>
      }
    >
      {rows.map(([label, value]) => (
        <ValueRow key={label} label={label} value={value} />
      ))}
    </Panel>
  );
}
