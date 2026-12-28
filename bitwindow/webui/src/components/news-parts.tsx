'use client';

import { useEffect, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Panel } from '@/components/modern/page';
import { Button, SwitchRow } from '@/components/modern/parts';
import type { EstimateNewsFeeResponse } from '@/gen/misc/v1/misc_pb';
import { formatSubunits } from '@/lib/format';
import { useNetwork } from '@/lib/queries';
import { formatAmount, otherUnit, useCoinUnit } from '@/lib/unit';

/** Amounts of the active network: coin in the unit of the app, other in the other unit, subunits always in the subunit. */
export function useMoney() {
  const { ticker } = useNetwork();
  const unit = useCoinUnit();
  return {
    ticker,
    unit,
    coin: (sats: bigint | number) => formatAmount(sats, unit, ticker),
    other: (sats: bigint | number) => formatAmount(sats, otherUnit(unit), ticker),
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
    <Panel
      title="Open Link?"
      onClose={onClose}
      footer={
        <div className="flex flex-col gap-2">
          <Button label="Cancel" onClick={onClose} />
          <Button label="Open Link" secondary onClick={open} />
        </div>
      }
    >
      <p className="line-clamp-3 text-[16px] leading-[1.25] font-medium">You clicked a link from a random crypto user.</p>
      <p className="mt-1 line-clamp-3 text-[16px] leading-[1.25]">Read the address. Open it only if you trust it.</p>
      <p className="mt-4 text-[16px] leading-[1.25] break-all select-text">{link.toString()}</p>
      <div className="mt-2">
        <SwitchRow title="Do Not Warn Me Again" value={off} onChange={setOff} />
      </div>
    </Panel>
  );
}
