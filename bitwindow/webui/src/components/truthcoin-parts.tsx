'use client';

import Link from 'next/link';
import { type ReactNode, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { CaretLeftIcon } from '@/components/icons';
import { Button, Card, cx, DetailGroup, DetailLine, DotsMenu, InlineError } from '@/components/ui';
import { WalletPasswordField, withWalletPassword } from '@/components/wallet-password';
import { errorText } from '@/components/l1-overview';
import { marketInitials } from '@/lib/truthcoin';

export const positive = 'var(--color-positive)';
export const negative = 'var(--color-negative)';

const palette = ['--color-accent', '--color-positive', '--color-info', '--color-negative', '--color-ecash'];

/** A segmented control. The active segment is a raised box. */
export function Segments<T extends string | number>({
  label,
  items,
  value,
  onChange,
  expand,
  className,
}: {
  label: string;
  items: { value: T; label: string }[];
  value: T | null;
  onChange: (value: T) => void;
  expand?: boolean;
  className?: string;
}) {
  return (
    <div
      role="tablist"
      aria-label={label}
      className={cx('flex shrink-0 rounded-card bg-sunken p-[3px]', expand ? 'w-full' : 'self-start', className)}
    >
      {items.map((item) => (
        <button
          key={item.value}
          type="button"
          role="tab"
          aria-selected={item.value === value}
          onClick={() => onChange(item.value)}
          className={cx(
            'flex h-[30px] items-center justify-center rounded-control px-3 text-[13px] whitespace-nowrap',
            expand && 'min-w-0 flex-1',
            item.value === value ? 'bg-surface font-semibold text-ink' : 'text-ink-2 hover:text-ink',
          )}
        >
          <span className="truncate">{item.label}</span>
        </button>
      ))}
    </div>
  );
}

/** The colored tile with the market initials. */
export function MarketAvatar({ title, size = 36 }: { title: string; size?: number }) {
  const color = `var(${palette[[...title].reduce((sum, c) => sum + c.charCodeAt(0), 0) % palette.length]})`;
  return (
    <div
      className="flex shrink-0 items-center justify-center rounded-control text-[12px] font-semibold"
      style={{ width: size, height: size, color, background: `color-mix(in srgb, ${color} 14%, transparent)` }}
    >
      {marketInitials(title)}
    </div>
  );
}

/** A big number of a page head: label, value and a grey line. */
export type HeadStat = { label: string; value: string; caption: string };

/** The head card of a page: title and a grey line, extra parts, the key numbers and a "···" menu. */
export function PageHead({
  title,
  subtitle,
  extra,
  stats,
  menu,
}: {
  title: string;
  subtitle: string;
  extra?: ReactNode;
  stats: HeadStat[];
  menu: { label: string; onSelect: () => void }[];
}) {
  return (
    <Card className="flex shrink-0 flex-col gap-4 p-4">
      <div className="flex items-start gap-3">
        <div className="flex min-w-0 flex-1 flex-col gap-1">
          <h1 className="text-[20px] leading-6 font-semibold">{title}</h1>
          <p className="text-[13px] text-ink-2">{subtitle}</p>
          {extra}
        </div>
        <DotsMenu label={`${title} menu`} items={menu} />
      </div>
      <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
        {stats.map((s) => (
          <div key={s.label} className="flex min-w-0 flex-col gap-0.5 rounded-control bg-chip px-3 py-2.5">
            <div className="truncate text-[12px] font-medium text-ink-2">{s.label}</div>
            <div className="truncate text-[18px] font-semibold">{s.value}</div>
            <div className="text-[12px] text-ink-2">{s.caption}</div>
          </div>
        ))}
      </div>
    </Card>
  );
}

/** "‹ Markets": the link back to the market list. */
export function BackLink({ href, label }: { href: string; label: string }) {
  return (
    <Link href={href} className="-ml-1 flex h-8 items-center gap-1 self-start rounded-control px-1 text-[13px] font-semibold text-ink-2 hover:text-ink">
      <CaretLeftIcon size={14} />
      {label}
    </Link>
  );
}

export function StatusPill({ label, tone }: { label: string; tone: 'success' | 'neutral' | 'error' }) {
  return (
    <span
      className={cx(
        'inline-flex h-[22px] items-center gap-1.5 rounded-small px-2 text-[12px] font-semibold whitespace-nowrap',
        tone === 'success' ? 'text-positive' : tone === 'error' ? 'text-negative' : 'text-ink-2',
      )}
      style={{
        background:
          tone === 'neutral' ? 'var(--color-chip)' : `color-mix(in srgb, ${tone === 'success' ? positive : negative} 12%, transparent)`,
      }}
    >
      {label}
    </span>
  );
}

/**
 * Asks before a call leaves the wallet, with the wallet password.
 * run gets the call options. A failed call shows its error and keeps the dialog open.
 */
export function ConfirmDialog({
  title,
  action,
  rows,
  run,
  onClose,
  children,
}: {
  title: string;
  action: string;
  rows: [string, string][];
  run: (options: { headers?: Record<string, string> }) => Promise<void>;
  onClose: () => void;
  children?: ReactNode;
}) {
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const submit = async () => {
    const options = withWalletPassword(password);
    setPassword('');
    setBusy(true);
    setError(null);
    try {
      await run(options);
      onClose();
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };
  return (
    <Dialog
      title={title}
      subtitle="Check the transaction before it goes to the chain."
      onClose={onClose}
      onSubmit={() => void submit()}
      closable={!busy}
      className="w-[440px]"
    >
      {children}
      {rows.length > 0 && (
        <DetailGroup>
          {rows.map(([label, value]) => (
            <DetailLine key={label} label={label} value={value} />
          ))}
        </DetailGroup>
      )}
      <WalletPasswordField id="truthcoin-confirm-password" value={password} onChange={setPassword} autoFocus readOnly={busy} />
      <InlineError>{error}</InlineError>
      <div className="flex justify-end gap-2">
        <Button variant="secondary" onClick={onClose} disabled={busy}>
          Back
        </Button>
        <Button type="submit" busy={busy}>
          {`Confirm ${action.toLowerCase()}`}
        </Button>
      </div>
    </Dialog>
  );
}

/** A message in place of a list, with one way forward. */
export function ListMessage({ message, action, onAction }: { message: string; action?: string; onAction?: () => void }) {
  return (
    <div className="flex flex-1 flex-col items-center justify-center gap-4 py-10 text-center">
      <p className="text-[15px] text-ink-2">{message}</p>
      {action && onAction && (
        <Button variant="secondary" onClick={onAction}>
          {action}
        </Button>
      )}
    </div>
  );
}

/** A note that a transaction went out, with its short txid. */
export function SentNote({ text, txid }: { text: string; txid: string | null }) {
  if (!txid) {
    return null;
  }
  return (
    <div role="status" className="text-[13px] text-ink-2">
      {text} TXID <span className="font-semibold text-ink">{txid.slice(0, 16)}</span>
    </div>
  );
}
