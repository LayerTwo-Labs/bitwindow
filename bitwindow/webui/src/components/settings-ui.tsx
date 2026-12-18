'use client';

import { type ReactNode, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { CaretLeftIcon, CheckCircleIcon, CheckIcon, RestartIcon, WarningCircleIcon, WarningIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { Button, cx, InlineError } from '@/components/ui';
import { WalletPasswordField, withWalletPassword } from '@/components/wallet-password';
import { isWrongPassword } from '@/lib/wallet-setup';

/** A titled panel of settings rows, divided by 1 px lines. */
export function SettingsGroup({
  title,
  description,
  children,
}: {
  title?: string;
  description?: string;
  children: ReactNode;
}) {
  return (
    <section className="flex flex-col">
      {title && <h3 className="mb-1 text-[13px] font-semibold">{title}</h3>}
      {description && <p className="mb-2 text-[12px] text-ink-2">{description}</p>}
      <div className="flex flex-col divide-y divide-line overflow-hidden rounded-card border border-line bg-surface">
        {children}
      </div>
    </section>
  );
}

/** One setting: label and description at the left, the control at the right. children go on a line below. */
export function SettingsRow({
  label,
  description,
  descriptionTone,
  leading,
  trailing,
  destructive,
  onClick,
  children,
}: {
  label: string;
  description?: string | null;
  descriptionTone?: 'error' | 'success';
  leading?: ReactNode;
  trailing?: ReactNode;
  destructive?: boolean;
  onClick?: () => void;
  children?: ReactNode;
}) {
  return (
    <div
      className={cx('flex flex-col gap-2 px-4 py-3', onClick && 'cursor-pointer hover:bg-canvas')}
      onClick={onClick}
    >
      <div className="flex items-center gap-3">
        {leading}
        <div className="flex min-w-0 flex-1 flex-col gap-0.5">
          <div className={cx('text-[13px]', destructive && 'text-negative')}>{label}</div>
          {description && (
            <div
              className={cx(
                'text-[12px] break-words whitespace-pre-line',
                descriptionTone === 'error' ? 'text-negative' : descriptionTone === 'success' ? 'text-positive' : 'text-ink-2',
              )}
            >
              {description}
            </div>
          )}
        </div>
        {trailing && <div className="ml-1 flex shrink-0 items-center gap-2">{trailing}</div>}
      </div>
      {children}
    </div>
  );
}

export function Toggle({
  label,
  checked,
  disabled,
  onChange,
}: {
  label: string;
  checked: boolean;
  disabled?: boolean;
  onChange: (next: boolean) => void;
}) {
  return (
    <button
      type="button"
      role="switch"
      aria-label={label}
      aria-checked={checked}
      disabled={disabled}
      onClick={() => onChange(!checked)}
      className={cx(
        'relative inline-flex h-6 w-10 shrink-0 items-center rounded-full transition-colors disabled:opacity-40',
        checked ? 'bg-accent' : 'bg-disabled',
      )}
    >
      <span
        className={cx(
          'absolute h-5 w-5 rounded-full bg-surface shadow-[0_1px_2px_rgba(0,0,0,0.2)] transition-[left]',
          checked ? 'left-[18px]' : 'left-0.5',
        )}
      />
    </button>
  );
}

export function Checkbox({ label, checked, onChange }: { label: string; checked: boolean; onChange: (next: boolean) => void }) {
  return (
    <button
      type="button"
      role="checkbox"
      aria-label={label}
      aria-checked={checked}
      onClick={(e) => {
        e.stopPropagation();
        onChange(!checked);
      }}
      className={cx(
        'flex h-[18px] w-[18px] shrink-0 items-center justify-center rounded-small border',
        checked ? 'border-accent bg-accent text-surface' : 'border-disabled bg-surface',
      )}
    >
      {checked && <CheckIcon size={12} />}
    </button>
  );
}

export function Select<T extends string>({
  label,
  value,
  options,
  disabled,
  onChange,
}: {
  label: string;
  value: T;
  options: { value: T; label: string }[];
  disabled?: boolean;
  onChange: (next: T) => void;
}) {
  return (
    <select
      aria-label={label}
      value={value}
      disabled={disabled}
      onChange={(e) => onChange(e.target.value as T)}
      className="h-9 max-w-[220px] min-w-0 rounded-control border border-line bg-surface px-2 text-[16px] text-ink disabled:text-ink-2 sm:text-[13px]"
    >
      {options.map((o) => (
        <option key={o.value} value={o.value}>
          {o.label}
        </option>
      ))}
    </select>
  );
}

export function Badge({ children, tone = 'neutral' }: { children: ReactNode; tone?: 'neutral' | 'warning' }) {
  return (
    <span
      className={cx(
        'inline-flex h-[22px] items-center rounded-small px-2 text-[12px] font-medium whitespace-nowrap',
        tone === 'warning' ? 'bg-accent-subtle text-accent' : 'bg-chip text-ink-2',
      )}
    >
      {children}
    </span>
  );
}

export function SmallButton(props: Parameters<typeof Button>[0]) {
  return <Button {...props} className={cx('h-8 px-3 text-[13px]', props.className)} />;
}

/** The time a finished step took, such as "4.2s". */
export function stepDuration(ms: number): string {
  return ms < 60_000 ? `${(ms / 1000).toFixed(1)}s` : `${Math.floor(ms / 60_000)}m ${Math.round((ms % 60_000) / 1000)}s`;
}

/** One step of a long action, with a dot for its state and the time it took. */
export function StepRow({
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
  ms: number | null;
}) {
  return (
    <div className="flex w-full items-center gap-3 rounded-small bg-surface p-3 text-[13px]">
      <span
        className={cx(
          'inline-block h-2 w-2 shrink-0 rounded-full',
          failed ? 'bg-negative' : done ? 'bg-positive' : active ? 'animate-pulse bg-accent' : 'bg-disabled',
        )}
      />
      <span className={cx('min-w-0 flex-1 break-words', failed && 'text-negative')}>{name}</span>
      {ms !== null && <span className="shrink-0 text-ink-2">{stepDuration(ms)}</span>}
    </div>
  );
}

/** A full-width page for one long action: an icon state, a title, a text, a step line and the buttons. */
export function StepPage({
  state,
  title,
  subtitle,
  detail,
  step,
  onBack,
  backDisabled,
  buttons,
  children,
}: {
  state: 'ready' | 'running' | 'done' | 'failed' | 'warning' | 'partial';
  title: string;
  subtitle?: string;
  detail?: string;
  step?: { name: string; active: boolean; done: boolean; ms: number | null };
  onBack: () => void;
  backDisabled?: boolean;
  buttons: ReactNode;
  children?: ReactNode;
}) {
  const mark =
    state === 'done' ? (
      <CheckCircleIcon size={28} className="shrink-0 text-positive" />
    ) : state === 'failed' ? (
      <WarningCircleIcon size={28} className="shrink-0 text-negative" />
    ) : state === 'warning' || state === 'partial' ? (
      <WarningIcon size={28} className={cx('shrink-0', state === 'warning' ? 'text-negative' : 'text-accent')} />
    ) : (
      <RestartIcon size={28} className="shrink-0 text-accent" />
    );
  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div className="mb-3 shrink-0">
        <button
          type="button"
          onClick={onBack}
          disabled={backDisabled}
          className="flex h-9 items-center gap-1 rounded-control px-2 text-[14px] text-ink hover:bg-surface disabled:text-ink-2"
        >
          <CaretLeftIcon size={12} /> Back
        </button>
      </div>
      <div className="mx-auto flex w-full max-w-[800px] min-h-0 flex-1 flex-col items-center gap-4 overflow-y-auto pb-6">
        <div className="flex items-center gap-3">
          {mark}
          <h1 className="text-[20px] leading-tight font-semibold sm:text-[24px]">{title}</h1>
        </div>
        {subtitle && <p className="text-center text-[13px] break-words whitespace-pre-line text-ink-2">{subtitle}</p>}
        {detail && <p className="text-center text-[12px] break-all text-ink-2">{detail}</p>}
        {step && <StepRow {...step} />}
        {children}
        <div className="flex w-full flex-wrap justify-end gap-3 pt-2">{buttons}</div>
      </div>
    </div>
  );
}

/**
 * A dialog that asks the wallet password, then runs one change with it. A wrong password asks again; other
 * errors show under the field.
 */
export function PasswordConfirmDialog({
  title,
  text,
  action,
  danger,
  onConfirm,
  onClose,
}: {
  title: string;
  text?: string;
  action: string;
  danger?: boolean;
  onConfirm: (opts: { headers?: Record<string, string> }) => Promise<void>;
  onClose: () => void;
}) {
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const submit = async () => {
    if (busy) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await onConfirm(withWalletPassword(password));
    } catch (err) {
      setBusy(false);
      setPassword('');
      setError(isWrongPassword(err) ? 'Incorrect password' : errorText(err));
      return;
    }
    setBusy(false);
    onClose();
  };
  return (
    <Dialog title={title} onClose={onClose} onSubmit={() => void submit()} closable={!busy} className="w-[480px]">
      {text && <p className="text-[13px] text-ink-2">{text}</p>}
      <WalletPasswordField id="confirm-password" value={password} onChange={setPassword} autoFocus readOnly={busy} />
      <InlineError>{error}</InlineError>
      <Button type="submit" variant={danger ? 'danger' : 'primary'} busy={busy} className="h-[52px] w-full rounded-full text-[16px]">
        {action}
      </Button>
    </Dialog>
  );
}
