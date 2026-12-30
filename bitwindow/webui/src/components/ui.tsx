'use client';

import { type ButtonHTMLAttributes, type InputHTMLAttributes, type ReactNode, type Ref, useEffect, useLayoutEffect, useRef, useState } from 'react';
import { CheckIcon, CloseIcon, DotsIcon, EyeIcon, EyeSlashIcon } from '@/components/icons';
import type { Tone } from '@/lib/l1';

export function cx(...names: (string | false | null | undefined)[]): string {
  return names.filter(Boolean).join(' ');
}

export function Card({ className, children }: { className?: string; children: ReactNode }) {
  return <section className={cx('rounded-panel bg-surface', className)}>{children}</section>;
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
        'inline-flex h-9 items-center justify-center rounded-full px-4 text-[14px] font-semibold whitespace-nowrap',
        variant === 'primary' && 'bg-ink text-surface enabled:hover:bg-ink/90 disabled:bg-sunken disabled:text-ink-2',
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
        'flex h-10 items-center rounded-card bg-sunken pr-3',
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
  rounded = 'rounded-card',
  role,
}: {
  trigger: (toggle: () => void) => ReactNode;
  children: (close: () => void) => ReactNode;
  align?: 'left' | 'right';
  className?: string;
  panelClassName?: string;
  /** The radius class of the panel. */
  rounded?: string;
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
            'absolute top-full z-30 mt-2 bg-surface shadow-[0_6px_24px_rgba(0,0,0,0.12)]',
            rounded,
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

/** A menu under a trigger. It closes on a pick, an outside click or Escape. large gives 56 px rows with an icon and a check. */
export function Menu({
  trigger,
  items,
  align = 'right',
  large = false,
  className,
}: {
  trigger: (open: () => void) => ReactNode;
  items: { label: string; onSelect: () => void; checked?: boolean; icon?: ReactNode }[];
  align?: 'left' | 'right';
  large?: boolean;
  className?: string;
}) {
  return (
    <Popover
      trigger={trigger}
      align={align}
      className={className}
      role="menu"
      rounded={large ? 'rounded-[24px]' : 'rounded-card'}
      panelClassName={cx('max-h-[calc(100dvh-5rem)] overflow-y-auto', large ? 'min-w-[280px] py-2' : 'min-w-[200px] py-1')}
    >
      {(close) =>
        items.map((item) => (
          <button
            key={item.label}
            type="button"
            role="menuitem"
            className={cx(
              'flex w-full items-center text-left whitespace-nowrap hover:bg-canvas',
              large ? 'h-14 gap-3 px-4 text-[17px]' : 'justify-between gap-4 px-3 py-[7px] text-[13px]',
            )}
            onClick={() => {
              close();
              item.onSelect();
            }}
          >
            {large ? (
              <>
                {item.icon}
                <span className="min-w-0 flex-1 truncate">{item.label}</span>
                <span className="flex w-5 shrink-0 justify-end">{item.checked && <CheckIcon size={20} />}</span>
              </>
            ) : (
              <>
                {item.label}
                {item.checked && <span className="h-[6px] w-[6px] rounded-full bg-accent" />}
              </>
            )}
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
