'use client';

import { type ReactNode, useEffect, useRef, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { CaretDownIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { Button, cx } from '@/components/ui';
import type { EstimateNewsFeeResponse } from '@/gen/misc/v1/misc_pb';
import { formatCoin, formatSubunits } from '@/lib/format';
import { webLink } from '@/lib/news';
import { useNetwork } from '@/lib/queries';

/** Amounts in the coin and in its subunit, for the active network. */
export function useMoney() {
  const { ticker } = useNetwork();
  return {
    ticker,
    coin: (sats: bigint | number) => formatCoin(sats, ticker.symbol),
    subunits: (sats: bigint | number) => formatSubunits(sats, ticker.subunit),
  };
}

export type FeeQuote = { pending: boolean; estimate: EstimateNewsFeeResponse | null; error: string | null };

/** The fee of one news action, read again a short time after each change of key. A null key clears it. */
export function useFeeQuote(key: string | null, load: () => Promise<EstimateNewsFeeResponse>): FeeQuote {
  const [quote, setQuote] = useState<FeeQuote>({ pending: false, estimate: null, error: null });
  const loadRef = useRef(load);
  loadRef.current = load;
  useEffect(() => {
    if (key === null) {
      setQuote({ pending: false, estimate: null, error: null });
      return;
    }
    setQuote({ pending: true, estimate: null, error: null });
    let live = true;
    const timer = setTimeout(async () => {
      try {
        const estimate = await loadRef.current();
        if (live) {
          setQuote({ pending: false, estimate, error: null });
        }
      } catch (err) {
        if (live) {
          setQuote({ pending: false, estimate: null, error: errorText(err) });
        }
      }
    }, 400);
    return () => {
      live = false;
      clearTimeout(timer);
    };
  }, [key]);
  return quote;
}

export function feeLine(estimate: EstimateNewsFeeResponse, coin: (sats: bigint) => string): string {
  return `≈ ${coin(estimate.feeSats)}  ·  ${estimate.vsize} vB at ${estimate.feeSatPerVbyte.toFixed(1)} sat/vB`;
}

export function FeeQuoteText({ quote, lead = '' }: { quote: FeeQuote; lead?: string }) {
  const { coin } = useMoney();
  if (quote.pending) {
    return <div className="text-[12px] whitespace-pre-wrap text-ink-2">{`${lead}Checking the fee…`}</div>;
  }
  if (quote.estimate) {
    return (
      <div className="text-[12px] whitespace-pre-wrap text-ink-2">{`${lead}Network fee: ${feeLine(quote.estimate, coin)}`}</div>
    );
  }
  if (quote.error) {
    return <div className="text-[12px] break-words text-negative">{`${lead}${quote.error}`}</div>;
  }
  return null;
}

export function TextArea({
  id,
  value,
  onChange,
  placeholder,
  rows,
  label,
}: {
  id: string;
  value: string;
  onChange: (value: string) => void;
  placeholder: string;
  rows: number;
  label?: string;
}) {
  return (
    <textarea
      id={id}
      aria-label={label ?? placeholder}
      value={value}
      onChange={(e) => onChange(e.target.value)}
      placeholder={placeholder}
      rows={rows}
      spellCheck={false}
      className="w-full resize-none rounded-control bg-sunken px-4 py-[10px] text-[16px] text-ink outline-none placeholder:text-ink-2 focus:outline-2 focus:outline-offset-1 focus:outline-accent/60 sm:text-[14px]"
    />
  );
}

export function Select<T extends string | number>({
  label,
  value,
  options,
  onChange,
  placeholder,
  className,
}: {
  label: string;
  value: T | null;
  options: { value: T; label: string }[];
  onChange: (value: T) => void;
  placeholder?: string;
  className?: string;
}) {
  return (
    <div className={cx('relative flex h-10 items-center rounded-control bg-sunken', className)}>
      <select
        aria-label={label}
        value={value === null ? '' : String(value)}
        onChange={(e) => {
          const picked = options.find((o) => String(o.value) === e.target.value);
          if (picked) {
            onChange(picked.value);
          }
        }}
        className="h-full w-full min-w-0 appearance-none truncate bg-transparent pr-8 pl-4 text-[16px] text-ink outline-none sm:text-[14px]"
      >
        {value === null && (
          <option value="" disabled>
            {placeholder}
          </option>
        )}
        {options.map((o) => (
          <option key={String(o.value)} value={String(o.value)}>
            {o.label}
          </option>
        ))}
      </select>
      <CaretDownIcon size={12} className="pointer-events-none absolute right-3 text-ink-2" />
    </div>
  );
}

export function LinkButton({ children, onClick, className }: { children: ReactNode; onClick: () => void; className?: string }) {
  return (
    <button type="button" onClick={onClick} className={cx('text-ink-2 underline hover:text-ink', className)}>
      {children}
    </button>
  );
}

const linkWarningOffKey = 'bitwindow.coinNews.linkWarningOff';

/** Opens a link from a story. The first time, a warning shows the full address. */
export function StoryLink({ link, className }: { link: URL; className?: string }) {
  const [asking, setAsking] = useState(false);
  const open = () => window.open(link.toString(), '_blank', 'noopener,noreferrer');
  return (
    <>
      <button
        type="button"
        className={cx('min-w-0 truncate text-left text-ink underline hover:text-accent', className)}
        onClick={() => (localStorage.getItem(linkWarningOffKey) === 'true' ? open() : setAsking(true))}
      >
        {link.toString()}
      </button>
      {asking && (
        <LinkWarningDialog
          link={link}
          onClose={(openIt, off) => {
            setAsking(false);
            if (openIt) {
              if (off) {
                localStorage.setItem(linkWarningOffKey, 'true');
              }
              open();
            }
          }}
        />
      )}
    </>
  );
}

function LinkWarningDialog({ link, onClose }: { link: URL; onClose: (open: boolean, off: boolean) => void }) {
  const [off, setOff] = useState(false);
  return (
    <Dialog title="Open link?" className="w-[460px]" onClose={() => onClose(false, false)} onSubmit={() => onClose(false, false)}>
      <div className="flex flex-col gap-1.5 text-[13px]">
        <div className="font-semibold">You clicked a link from a random crypto user.</div>
        <div>Read the address. Open it only if you trust it.</div>
      </div>
      <div className="rounded-control bg-sunken p-2 font-mono text-[13px] break-all select-text">{link.toString()}</div>
      <label className="flex items-center gap-2 text-[13px]">
        <input type="checkbox" checked={off} onChange={(e) => setOff(e.target.checked)} />
        Do not warn me again
      </label>
      <div className="flex justify-end gap-1.5">
        <Button variant="secondary" onClick={() => onClose(true, off)}>
          Open link
        </Button>
        <Button type="submit">Cancel</Button>
      </div>
    </Dialog>
  );
}

/** A story or comment link, or the plain text when it is no web address. */
export function LinkOrText({ url, className }: { url: string; className?: string }) {
  const link = webLink(url);
  if (link) {
    return <StoryLink link={link} className={className} />;
  }
  return url ? <div className={cx('break-all text-ink-2 select-text', className)}>{url}</div> : null;
}
