'use client';

import { type ButtonHTMLAttributes, type InputHTMLAttributes, type ReactNode, type Ref, useEffect, useLayoutEffect, useRef, useState } from 'react';
import { CheckIcon, CloseIcon, DotsIcon, EyeIcon, EyeSlashIcon, SwapIcon } from '@/components/icons';
import type { Tone } from '@/lib/l1';

export function cx(...names: (string | false | null | undefined)[]): string {
  return names.filter(Boolean).join(' ');
}

export function Card({ className, children }: { className?: string; children: ReactNode }) {
  return <section className={cx('rounded-card border border-line bg-surface', className)}>{children}</section>;
}

type ButtonProps = ButtonHTMLAttributes<HTMLButtonElement> & {
  variant?: 'primary' | 'secondary' | 'ghost' | 'danger';
  busy?: boolean;
};

export function Button({ variant = 'primary', busy = false, className, children, disabled, ...rest }: ButtonProps) {
  return (
    <button
      type="button"
      disabled={disabled || busy}
      className={cx(
        'inline-flex h-9 items-center justify-center rounded-control px-4 text-[14px] font-semibold whitespace-nowrap',
        variant === 'primary' && 'bg-accent text-surface enabled:hover:bg-accent/90 disabled:bg-disabled',
        variant === 'secondary' && 'bg-sunken text-ink enabled:hover:bg-sunken/90 disabled:text-ink-2',
        variant === 'ghost' && 'text-ink enabled:hover:bg-canvas disabled:text-ink-2',
        variant === 'danger' && 'bg-negative text-surface enabled:hover:bg-negative/90 disabled:bg-disabled',
        className,
      )}
      {...rest}
    >
      {busy ? 'Wait' : children}
    </button>
  );
}

export function IconButton({
  label,
  className,
  children,
  ...rest
}: ButtonHTMLAttributes<HTMLButtonElement> & { label: string }) {
  return (
    <button
      type="button"
      aria-label={label}
      title={label}
      className={cx(
        'inline-flex h-7 w-7 items-center justify-center rounded-control bg-sunken text-ink hover:bg-sunken/80',
        className,
      )}
      {...rest}
    >
      {children}
    </button>
  );
}

export function CloseButton({ onClick }: { onClick: () => void }) {
  return (
    <IconButton label="Close" onClick={onClick}>
      <CloseIcon size={14} />
    </IconButton>
  );
}

/** A grey label over a large amount and its subunit line. The swap icon swaps the two lines. */
export function AmountBlock({
  label,
  amount,
  subunits,
  className,
  amountClassName,
}: {
  label?: string;
  amount: string;
  subunits?: string;
  className?: string;
  amountClassName?: string;
}) {
  const [swapped, setSwapped] = useState(false);
  const big = subunits && swapped ? subunits : amount;
  const small = subunits ? (swapped ? amount : subunits) : null;
  return (
    <div className={cx('flex min-w-0 flex-col', className)}>
      {label && <div className="mb-0.5 text-[12px] font-medium text-ink-2">{label}</div>}
      <div className={cx('text-[28px] leading-[36px] font-semibold tracking-[-0.01em] whitespace-nowrap', amountClassName)}>
        {big}
      </div>
      {small && (
        <div className="mt-0.5 flex items-center gap-1.5 text-[14px] font-medium text-ink-2">
          <span className="whitespace-nowrap">{small}</span>
          <button
            type="button"
            aria-label="Swap units"
            className="rounded-control p-0.5 hover:bg-canvas"
            onClick={() => setSwapped(!swapped)}
          >
            <SwapIcon size={14} />
          </button>
        </div>
      )}
    </div>
  );
}

export function Stat({ label, value, loading }: { label: string; value: string; loading?: boolean }) {
  return (
    <div className="flex flex-col gap-0.5 whitespace-nowrap">
      <div className="text-[12px] font-medium text-ink-2">{label}</div>
      <div className={cx('text-[14px] font-medium', loading && 'text-ink-2')}>{loading ? '…' : value}</div>
    </div>
  );
}

const toneClass: Record<Tone, string> = {
  success: 'bg-positive',
  warning: 'bg-accent',
  info: 'bg-info',
  error: 'bg-negative',
  neutral: 'bg-ink-2',
};

export function StatusDot({ tone, className }: { tone: Tone; className?: string }) {
  return <span className={cx('inline-block h-[7px] w-[7px] shrink-0 rounded-full', toneClass[tone], className)} />;
}

/** A status dot, the state and its detail. onDetail shows the detail as a link that runs it. */
export function StatusCell({
  tone,
  label,
  detail,
  onDetail,
}: {
  tone: Tone;
  label: string;
  detail?: string;
  onDetail?: () => void;
}) {
  return (
    <div className="flex min-w-0 flex-col">
      <div className="flex items-center gap-1.5">
        <StatusDot tone={tone} />
        <span className="truncate text-[13px] font-semibold">{label}</span>
      </div>
      {detail &&
        (onDetail ? (
          <button
            type="button"
            onClick={onDetail}
            className="truncate pl-[13px] text-left text-[12px] text-ink-2 underline hover:text-ink"
          >
            {detail}
          </button>
        ) : (
          <div className="truncate pl-[13px] text-[12px] text-ink-2">{detail}</div>
        ))}
    </div>
  );
}

export function StatusChip({ tone, label }: { tone: Tone; label: string }) {
  return (
    <div className="inline-flex h-[28px] items-center gap-2 self-start rounded-control border border-line bg-sunken px-3 text-[13px] font-semibold text-ink-2">
      <StatusDot tone={tone} />
      {label}
    </div>
  );
}

export function DetailGroup({ title, children }: { title?: string; children: ReactNode }) {
  return (
    <div className="flex flex-col gap-2">
      {title && <div className="text-[13px] font-semibold">{title}</div>}
      <div className="flex flex-col gap-[13px] rounded-control bg-chip px-3 py-[13px]">{children}</div>
    </div>
  );
}

export function DetailLine({ label, value, title }: { label: ReactNode; value: ReactNode; title?: string }) {
  return (
    <div className="flex items-start gap-4 text-[13px] leading-4">
      <div className="shrink-0 text-ink-2">{label}</div>
      <div className="min-w-0 flex-1 text-right font-semibold break-words" title={title}>
        {value}
      </div>
    </div>
  );
}

/** A label over a long value, such as a txid. */
export function StackedDetail({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex flex-col gap-1 text-[13px] leading-4">
      <div className="text-ink-2">{label}</div>
      <div className="font-semibold break-all">{value}</div>
    </div>
  );
}

export function FieldLabel({ htmlFor, children }: { htmlFor?: string; children: ReactNode }) {
  return (
    <label htmlFor={htmlFor} className="mb-2 block text-[12px] font-semibold">
      {children}
    </label>
  );
}

export function TextInput({
  className,
  leading,
  trailing,
  ...rest
}: InputHTMLAttributes<HTMLInputElement> & { leading?: ReactNode; trailing?: ReactNode; ref?: Ref<HTMLInputElement> }) {
  return (
    <div
      className={cx(
        'flex h-10 items-center rounded-control bg-sunken pr-3 focus-within:outline-2 focus-within:outline-offset-1 focus-within:outline-accent/60',
        className,
      )}
    >
      {leading}
      <input
        className="h-full min-w-0 flex-1 bg-transparent px-4 text-[16px] text-ink outline-none sm:text-[14px]"
        autoComplete="off"
        spellCheck={false}
        {...rest}
      />
      {trailing}
    </div>
  );
}

/**
 * A password field with a button that shows or hides the text. It starts hidden.
 * The value goes only to the DOM property, so the secret never shows in an attribute.
 */
export function SecretInput({
  value,
  autoComplete,
  ...rest
}: Omit<InputHTMLAttributes<HTMLInputElement>, 'type' | 'autoComplete' | 'value' | 'defaultValue'> & {
  value: string;
  autoComplete: 'current-password' | 'new-password' | 'off';
}) {
  const [shown, setShown] = useState(false);
  const input = useRef<HTMLInputElement>(null);
  useLayoutEffect(() => {
    if (input.current && input.current.value !== value) {
      input.current.value = value;
    }
  }, [value]);
  const Icon = shown ? EyeSlashIcon : EyeIcon;
  return (
    <TextInput
      {...rest}
      ref={input}
      type={shown ? 'text' : 'password'}
      autoComplete={autoComplete}
      autoCapitalize="none"
      autoCorrect="off"
      trailing={
        <button
          type="button"
          aria-label={shown ? 'Hide password' : 'Show password'}
          aria-pressed={shown}
          className="-mr-1.5 flex size-8 shrink-0 items-center justify-center rounded-control text-ink hover:bg-canvas"
          onClick={() => setShown(!shown)}
        >
          <Icon size={20} />
        </button>
      }
    />
  );
}

export function MaxButton({ onClick }: { onClick: () => void }) {
  return (
    <button type="button" className="text-[12px] font-semibold hover:text-accent" onClick={onClick}>
      MAX
    </button>
  );
}

export function InlineError({ children }: { children: ReactNode }) {
  if (!children) {
    return null;
  }
  return (
    <div role="alert" className="text-[13px] [overflow-wrap:anywhere] text-negative">
      {children}
    </div>
  );
}

/** A panel under a trigger. It closes on an outside click or Escape. */
export function Popover({
  trigger,
  children,
  align = 'right',
  className,
  panelClassName,
  role,
}: {
  trigger: (toggle: () => void) => ReactNode;
  children: (close: () => void) => ReactNode;
  align?: 'left' | 'right';
  className?: string;
  panelClassName?: string;
  role?: string;
}) {
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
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
    <div ref={ref} className={cx('relative', className)}>
      {trigger(() => setOpen(!open))}
      {open && (
        <div
          role={role}
          className={cx(
            'absolute top-full z-30 mt-1 rounded-card border border-line bg-surface shadow-[0_4px_16px_rgba(0,0,0,0.08)]',
            align === 'right' ? 'right-0' : 'left-0',
            panelClassName,
          )}
        >
          {children(() => setOpen(false))}
        </div>
      )}
    </div>
  );
}

/** A small menu under a trigger. It closes on a pick, an outside click or Escape. */
export function Menu({
  trigger,
  items,
  align = 'right',
  className,
}: {
  trigger: (open: () => void) => ReactNode;
  items: { label: string; onSelect: () => void; checked?: boolean }[];
  align?: 'left' | 'right';
  className?: string;
}) {
  return (
    <Popover
      trigger={trigger}
      align={align}
      className={className}
      role="menu"
      panelClassName="max-h-[calc(100dvh-5rem)] min-w-[160px] overflow-y-auto py-1"
    >
      {(close) =>
        items.map((item) => (
          <button
            key={item.label}
            type="button"
            role="menuitem"
            className="flex w-full items-center justify-between gap-4 px-3 py-[7px] text-left text-[13px] whitespace-nowrap hover:bg-canvas"
            onClick={() => {
              close();
              item.onSelect();
            }}
          >
            {item.label}
            {item.checked && <span className="h-[6px] w-[6px] rounded-full bg-accent" />}
          </button>
        ))
      }
    </Popover>
  );
}

export function DotsMenu({ label, items }: { label: string; items: { label: string; onSelect: () => void }[] }) {
  return (
    <Menu
      items={items}
      trigger={(toggle) => (
        <IconButton label={label} onClick={toggle} className="text-ink-2">
          <DotsIcon size={14} />
        </IconButton>
      )}
    />
  );
}

/** The plain "···" menu at the end of a table row. */
export function RowMenu({ label, items }: { label: string; items: { label: string; onSelect: () => void }[] }) {
  return (
    <div className="flex justify-end" onClick={(e) => e.stopPropagation()}>
      <Menu
        items={items}
        trigger={(toggle) => (
          <button
            type="button"
            aria-label={label}
            className="flex h-6 w-6 items-center justify-center rounded-control text-ink-2 hover:bg-sunken"
            onClick={toggle}
          >
            <DotsIcon size={14} />
          </button>
        )}
      />
    </div>
  );
}

/** The 380 px panel beside a table. */
export function SidePanel({
  title,
  actions,
  onClose,
  children,
}: {
  title: string;
  actions?: ReactNode;
  onClose: () => void;
  children: ReactNode;
}) {
  return (
    <Card className="flex w-full shrink-0 flex-col overflow-hidden md:w-[380px]">
      <div className="flex items-center gap-2 px-4 pt-4 pb-3">
        <h2 className="min-w-0 flex-1 truncate text-[16px] font-semibold">{title}</h2>
        {actions}
        <CloseButton onClick={onClose} />
      </div>
      <div className="flex min-h-0 flex-1 flex-col gap-4 overflow-y-auto px-4 pb-4">{children}</div>
    </Card>
  );
}

export async function copyText(text: string): Promise<void> {
  if (window.isSecureContext && navigator.clipboard) {
    await navigator.clipboard.writeText(text);
    return;
  }
  // A plain-HTTP origin off loopback has no Clipboard API.
  const area = document.createElement('textarea');
  area.value = text;
  area.setAttribute('readonly', '');
  area.style.position = 'fixed';
  area.style.opacity = '0';
  document.body.append(area);
  area.select();
  const copied = document.execCommand('copy');
  area.remove();
  if (!copied) {
    throw new Error('The browser refused to copy.');
  }
}

/** A checkbox with its label at the right. */
export function LabeledCheckbox({ label, checked, onChange }: { label: string; checked: boolean; onChange: (next: boolean) => void }) {
  return (
    <button
      type="button"
      role="checkbox"
      aria-checked={checked}
      onClick={() => onChange(!checked)}
      className="flex min-h-9 shrink-0 items-center gap-2 text-left text-[13px]"
    >
      <span
        className={cx(
          'flex h-[18px] w-[18px] shrink-0 items-center justify-center rounded-small border',
          checked ? 'border-accent bg-accent text-surface' : 'border-disabled bg-surface',
        )}
      >
        {checked && <CheckIcon size={12} />}
      </span>
      {label}
    </button>
  );
}
