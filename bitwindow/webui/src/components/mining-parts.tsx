'use client';

import { type ReactNode, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { QuestionIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { Button, Card, cx, InlineError } from '@/components/ui';
import { WalletPasswordField, withWalletPassword } from '@/components/wallet-password';
import type { CallOptions } from '@/lib/regtest-miner';

/** A "?" button that opens a text about a number. */
export function InfoButton({ title, message }: { title: string; message: string }) {
  const [open, setOpen] = useState(false);
  return (
    <>
      <button
        type="button"
        aria-label={`About ${title}`}
        title={message}
        className="-m-1.5 flex h-6 w-6 shrink-0 items-center justify-center rounded-control text-ink-2 hover:text-ink"
        onClick={() => setOpen(true)}
      >
        <QuestionIcon size={12} />
      </button>
      {open && (
        <Dialog title={title} onClose={() => setOpen(false)} onSubmit={() => setOpen(false)} className="w-[420px]">
          <p className="text-[13px] leading-5">{message}</p>
        </Dialog>
      )}
    </>
  );
}

/** A key number of a mining strip: a label with an optional info button, the value and a grey line under it. */
export function MiningStat({
  label,
  value,
  subtitle,
  info,
  positive,
}: {
  label: string;
  value: string;
  subtitle?: string;
  info?: string;
  positive?: boolean;
}) {
  return (
    <div className="flex min-w-0 flex-col gap-0.5">
      <div className="flex items-center gap-1 text-[12px] font-medium text-ink-2">
        <span className="truncate">{label}</span>
        {info && <InfoButton title={label} message={info} />}
      </div>
      <div className={cx('text-[18px] leading-6 font-semibold whitespace-nowrap', positive && 'text-positive')}>
        {value}
      </div>
      {subtitle && <div className="truncate text-[12px] text-ink-2">{subtitle}</div>}
    </div>
  );
}

/** A strip of a mining tab: the title with its subtitle or error, the stats, the status and the actions. */
export function MiningStrip({
  title,
  subtitle,
  error,
  stats,
  status,
  actions,
}: {
  title: string;
  subtitle?: string | null;
  error?: string | null;
  stats?: ReactNode;
  status?: ReactNode;
  actions?: ReactNode;
}) {
  return (
    <Card className="flex shrink-0 flex-wrap items-center gap-x-8 gap-y-4 px-4 py-[14px]">
      <div className="flex w-full min-w-0 flex-col gap-1 sm:w-auto sm:max-w-[420px]">
        <h1 className="text-[16px] font-semibold">{title}</h1>
        {error ? (
          <div role="alert" className="text-[12px] break-words text-negative">
            {error}
          </div>
        ) : (
          subtitle && <p className="text-[12px] text-ink-2">{subtitle}</p>
        )}
      </div>
      {stats && (
        <div className="grid w-full min-w-0 grid-cols-2 items-start gap-x-6 gap-y-3 sm:flex sm:w-auto sm:flex-1 sm:flex-wrap sm:gap-x-8">
          {stats}
        </div>
      )}
      {(status || actions) && (
        <div className="flex flex-wrap items-center gap-2">
          {status}
          {actions}
        </div>
      )}
    </Card>
  );
}

/** A card with a title, an optional line under it and a part at the end of the title row. */
export function TitledCard({
  title,
  subtitle,
  headerEnd,
  error,
  children,
  className,
}: {
  title?: string;
  subtitle?: string;
  headerEnd?: ReactNode;
  error?: string | null;
  children: ReactNode;
  className?: string;
}) {
  return (
    <Card className={cx('flex min-w-0 shrink-0 flex-col gap-3 p-4', className)}>
      {(title || headerEnd) && (
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex min-w-0 flex-col gap-0.5">
            {title && <h2 className="text-[14px] font-semibold">{title}</h2>}
            {subtitle && <p className="text-[12px] text-ink-2">{subtitle}</p>}
          </div>
          {headerEnd}
        </div>
      )}
      <InlineError>{error}</InlineError>
      {children}
    </Card>
  );
}

/** A row of buttons that picks one value. */
export function ToggleGroup<T extends string | number>({
  label,
  items,
  value,
  onChange,
}: {
  label: string;
  items: [T, string][];
  value: T;
  onChange: (value: T) => void;
}) {
  return (
    <div role="radiogroup" aria-label={label} className="flex rounded-control bg-sunken p-[3px]">
      {items.map(([v, text]) => (
        <button
          key={String(v)}
          type="button"
          role="radio"
          aria-checked={v === value}
          onClick={() => onChange(v)}
          className={cx(
            'h-7 rounded-small px-3 text-[13px] whitespace-nowrap',
            v === value ? 'bg-surface font-semibold text-ink' : 'text-ink-2 hover:text-ink',
          )}
        >
          {text}
        </button>
      ))}
    </div>
  );
}

/** A dialog that runs one sensitive call with the wallet password. A failure stays in the dialog. */
export function PasswordActionDialog({
  id,
  title,
  subtitle,
  action,
  failure,
  onRun,
  onClose,
  children,
}: {
  id: string;
  title: string;
  subtitle?: string;
  action: string;
  /** The start of the error text. With none, the error shows alone. */
  failure?: string;
  onRun: (options: CallOptions, password: string) => Promise<void>;
  onClose: () => void;
  children?: ReactNode;
}) {
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const submit = async () => {
    const typed = password;
    setPassword('');
    setBusy(true);
    setError(null);
    try {
      await onRun(withWalletPassword(typed), typed);
      onClose();
    } catch (err) {
      setError(failure ? `${failure}: ${errorText(err)}` : errorText(err));
      setBusy(false);
    }
  };
  return (
    <Dialog
      title={title}
      subtitle={subtitle}
      onClose={onClose}
      onSubmit={() => void submit()}
      closable={!busy}
      className="w-[420px]"
    >
      {children}
      <WalletPasswordField id={id} value={password} onChange={setPassword} autoFocus readOnly={busy} />
      <InlineError>{error}</InlineError>
      <Button type="submit" busy={busy} className="w-full">
        {action}
      </Button>
    </Dialog>
  );
}

/** An area chart with a grid and the times under it. */
export function AreaChart({ paths, labels }: { paths: { line: string; area: string } | null; labels: string[] }) {
  const width = 600;
  const height = 160;
  return (
    <div className="flex flex-col gap-2">
      <svg
        viewBox={`0 0 ${width} ${height}`}
        preserveAspectRatio="none"
        className="h-[160px] w-full"
        role="img"
        aria-label="Hashrate chart"
      >
        <defs>
          <linearGradient id="hashrate-fill" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0" stopColor="var(--color-accent)" stopOpacity="0.28" />
            <stop offset="1" stopColor="var(--color-accent)" stopOpacity="0.02" />
          </linearGradient>
        </defs>
        {[0, 1, 2, 3, 4].map((i) => (
          <line
            key={i}
            x1="0"
            x2={width}
            y1={(height * i) / 4}
            y2={(height * i) / 4}
            stroke="var(--color-line)"
            strokeWidth="1"
            vectorEffect="non-scaling-stroke"
          />
        ))}
        {paths && (
          <>
            <path d={paths.area} fill="url(#hashrate-fill)" />
            <path
              d={paths.line}
              fill="none"
              stroke="var(--color-accent)"
              strokeWidth="1.5"
              vectorEffect="non-scaling-stroke"
            />
          </>
        )}
      </svg>
      {labels.length > 0 && (
        <div className="flex justify-between text-[12px] text-ink-2">
          {labels.map((label, i) => (
            <span key={`${i}-${label}`}>{label}</span>
          ))}
        </div>
      )}
    </div>
  );
}
