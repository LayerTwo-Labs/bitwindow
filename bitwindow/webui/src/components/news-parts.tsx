'use client';

import { useEffect, useRef, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { Button } from '@/components/ui';
import type { EstimateNewsFeeResponse } from '@/gen/misc/v1/misc_pb';
import { formatCoin, formatSubunits } from '@/lib/format';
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

const linkWarningOffKey = 'bitwindow.coinNews.linkWarningOff';

function openLink(link: URL) {
  window.open(link.toString(), '_blank', 'noopener,noreferrer');
}

/** Opens a link from a story, or calls ask while the user still wants the warning. */
export function openStoryLink(link: URL, ask: () => void) {
  if (localStorage.getItem(linkWarningOffKey) === 'true') {
    openLink(link);
  } else {
    ask();
  }
}

/** The warning before a story link opens. It shows the full address. */
export function StoryLinkWarning({ link, onClose }: { link: URL; onClose: () => void }) {
  const [off, setOff] = useState(false);
  const open = () => {
    if (off) {
      localStorage.setItem(linkWarningOffKey, 'true');
    }
    openLink(link);
    onClose();
  };
  return (
    <Dialog title="Open link?" className="w-[460px]" onClose={onClose} onSubmit={onClose}>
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
        <Button variant="secondary" onClick={open}>
          Open link
        </Button>
        <Button type="submit">Cancel</Button>
      </div>
    </Dialog>
  );
}
