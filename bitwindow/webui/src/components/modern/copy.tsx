'use client';

import { useEffect, useRef, useState } from 'react';
import { FieldButton } from '@/components/modern/field';
import { Icon, type ModernIconName } from '@/components/modern/icon';
import { Address, Button, plainError, RoundButton } from '@/components/modern/parts';
import { copyText, cx } from '@/components/ui';
import { haptic } from '@/lib/haptic';
import { notifications } from '@/lib/notifications';

const clamp = { 1: 'line-clamp-1', 2: 'line-clamp-2', 4: 'line-clamp-4', 8: 'line-clamp-8', 12: 'line-clamp-12' } as const;

/** How long a copy button shows that it copied. */
export const copiedMs = 2000;

export type Copy = {
  /** Copies text with a haptic tap. Call it in the user gesture. A promise of null copies nothing. */
  copy: (text: string | Promise<string | null>) => void;
  /** The error of the last try. */
  error: string | null;
  /** The text of the last copy, for copiedMs after it. */
  copied: string | null;
};

/** Copies text, and keeps the error of the last try and the text it copied a moment ago. onError takes the error in place of error. */
export function useCopy(onError?: (message: string) => void): Copy {
  const [error, setError] = useState<string | null>(null);
  const [copied, setCopied] = useState<string | null>(null);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  useEffect(() => () => clearTimeout(timer.current), []);
  const write = async (value: string) => {
    await copyText(value);
    clearTimeout(timer.current);
    setCopied(value);
    timer.current = setTimeout(() => setCopied(null), copiedMs);
  };
  const copy = (text: string | Promise<string | null>) => {
    setError(null);
    haptic();
    // A string goes to the clipboard in this gesture: Safari refuses a write after it.
    const done = typeof text === 'string' ? write(text) : text.then((value) => (value === null ? undefined : write(value)));
    done.catch((e: unknown) => {
      const message = `Could not copy: ${e instanceof Error ? e.message : String(e)}`;
      if (onError) onError(message);
      else setError(message);
    });
  };
  return { copy, error, copied };
}

/** Shows a copy error as a toast, for a copy button with no room for an error line. */
export function copyErrorToast(message: string) {
  notifications.add({ title: plainError(message), content: '', kind: 'error' });
}

/** The icon of a copy button: a check for copiedMs after a copy. */
export function copyIcon(copied: boolean, icon: ModernIconName = 'copy'): ModernIconName {
  return copied ? 'check' : icon;
}

/** The label of a copy button: "Copied" for copiedMs after a copy. */
export function copyLabel(copied: boolean, label: string): string {
  return copied ? 'Copied' : label;
}

/** A full-width button that copies text, and shows "Copied" with a check for a moment. Null text dims it. */
export function CopyButton({ text, label = 'Copy', secondary }: { text: string | null; label?: string; secondary?: boolean }) {
  const { copy, copied } = useCopy(copyErrorToast);
  const done = text !== null && copied === text;
  return (
    <Button
      label={copyLabel(done, label)}
      icon={done ? 'check' : undefined}
      secondary={secondary}
      onClick={text === null ? null : () => copy(text)}
    />
  );
}

/** A text link that copies text, and shows "Copied" for a moment in the width of its label. */
export function CopyLink({ text, label = 'Copy' }: { text: string | null; label?: string }) {
  const { copy, copied } = useCopy(copyErrorToast);
  const done = text !== null && copied === text;
  return (
    <button
      type="button"
      disabled={text === null}
      onClick={text === null ? undefined : () => copy(text)}
      className="grid shrink-0 rounded-[6px] py-1.5 text-[14px] leading-[1.25] font-medium whitespace-nowrap hover:text-accent disabled:opacity-45"
    >
      <span aria-hidden className="invisible col-start-1 row-start-1">
        {label}
      </span>
      <span className="col-start-1 row-start-1">{copyLabel(done, label)}</span>
    </button>
  );
}

/** A small icon button in a field or a card head that copies text, and shows a check for a moment. */
export function CopyFieldButton({ text, label }: { text: string | null; label: string }) {
  const { copy, copied } = useCopy(copyErrorToast);
  const done = text !== null && copied === text;
  return <FieldButton icon={copyIcon(done)} label={copyLabel(done, label)} onClick={text ? () => copy(text) : null} />;
}

/** A round icon button that copies text, and shows a check for a moment. */
export function CopyRoundButton({ text, label, onCard }: { text: string | null; label: string; onCard?: boolean }) {
  const { copy, copied } = useCopy(copyErrorToast);
  const done = text !== null && copied === text;
  return <RoundButton icon={copyIcon(done)} label={copyLabel(done, label)} onCard={onCard} onClick={text ? () => copy(text) : null} />;
}

/** An address that copies itself on a tap, and shows "Copied" with a check in its place for a moment. */
export function CopyAddress({ address, center, className }: { address: string; center?: boolean; className?: string }) {
  const { copy, copied } = useCopy(copyErrorToast);
  const done = copied === address;
  return (
    <button type="button" aria-label={copyLabel(done, 'Copy address')} onClick={() => copy(address)} className={cx('grid', className)}>
      <span className={cx('col-start-1 row-start-1', done && 'invisible')}>
        <Address address={address} center={center} />
      </span>
      {done && (
        <span className={cx('col-start-1 row-start-1 flex items-center gap-1.5 text-[16px] font-medium text-positive', center && 'justify-center')}>
          <Icon name="check" size={20} />
          Copied
        </span>
      )}
    </button>
  );
}

/** A name over its value, with a copy button at the end. A tap runs onClick, or copies the value. */
export function CopyRow({
  label,
  value,
  short,
  lines = 1,
  onClick,
}: {
  label: string;
  /** The text that the button copies. Null or empty dims the row. */
  value: string | null | undefined;
  /** Shows in place of value, for a long value. */
  short?: string;
  lines?: keyof typeof clamp;
  onClick?: () => void;
}) {
  const { copy, error, copied } = useCopy();
  const text = value ?? '';
  const empty = text === '';
  const body = (
    <div className="flex min-w-0 flex-1 flex-col gap-0.5 text-left">
      <div className="text-[16px] leading-[1.25]">{label}</div>
      <div className={cx('text-[14px] leading-[1.25] break-all text-ink-2', clamp[lines])}>{empty ? '—' : (short ?? text)}</div>
      {error && (
        <div role="alert" className="text-[14px] leading-[1.25] text-negative">
          {plainError(error)}
        </div>
      )}
    </div>
  );
  return (
    <div className="flex items-center gap-3 rounded-[12px] py-2">
      {empty ? (
        body
      ) : (
        <button type="button" onClick={onClick ?? (() => copy(text))} className="flex min-w-0 flex-1 hover:opacity-80">
          {body}
        </button>
      )}
      <div className={cx(empty && 'invisible')}>
        <FieldButton icon={copyIcon(copied === text)} label={copyLabel(copied === text, `Copy ${label}`)} onClick={() => copy(text)} />
      </div>
    </div>
  );
}

/** Text in the mono font, for a diagram or a long value. */
export function Mono({ children }: { children: string }) {
  return <pre className="font-mono text-[11px] leading-[1.5] break-all whitespace-pre-wrap select-text">{children}</pre>;
}
