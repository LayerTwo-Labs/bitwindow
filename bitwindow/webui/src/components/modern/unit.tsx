'use client';

import { AmountField } from '@/components/modern/field';
import { Icon } from '@/components/modern/icon';
import type { Ticker } from '@/lib/ticker';
import {
  amountInput,
  type CoinUnit,
  formatAmount,
  otherUnit,
  parseAmount,
  storeUnit,
  unitSymbol,
  useCoinUnit,
} from '@/lib/unit';

/** An amount in the other unit. A click makes it the unit of the app. */
export function UnitSwitch({ text }: { text: string }) {
  const unit = useCoinUnit();
  return (
    <button
      type="button"
      aria-label={`${text}, switch the unit`}
      onClick={() => storeUnit(otherUnit(unit))}
      className="inline-flex min-w-0 items-center gap-1.5 text-[16px] leading-[1.25] text-ink-2"
    >
      <span className="truncate">{text}</span>
      <Icon name="arrowRightLeft" size={12} className="shrink-0 rotate-90" />
    </button>
  );
}

/** sats in the other unit of the app, with the switch. */
export function OtherUnit({ sats, ticker }: { sats: bigint; ticker: Ticker }) {
  const unit = useCoinUnit();
  return <UnitSwitch text={formatAmount(sats, otherUnit(unit), ticker)} />;
}

/**
 * The large coin amount at the top of a form, typed in the unit of the app, with the other unit and Max under it.
 * value is coin text, such as "0.25", so the amount stays the same when the unit changes.
 */
export function CoinAmountField({
  value,
  onChange,
  ticker,
  onMax,
  label,
}: {
  value: string;
  onChange: (value: string) => void;
  ticker: Ticker;
  onMax?: (() => void) | null;
  label?: string;
}) {
  const unit = useCoinUnit();
  const sats = parseAmount(value, 'coin');
  return (
    <AmountField
      value={shownText(value, sats, unit)}
      onChange={(text) => {
        const coin = typedCoinText(text, unit);
        if (coin !== null) {
          onChange(coin);
        }
      }}
      unit={unitSymbol(unit, ticker)}
      other={<OtherUnit sats={sats ?? 0n} ticker={ticker} />}
      onMax={onMax}
      label={label}
    />
  );
}

function shownText(value: string, sats: bigint | null, unit: CoinUnit): string {
  return unit === 'coin' || sats === null ? value : amountInput(sats, unit);
}

/** The coin text of text typed in unit, or null for text that is no amount in the subunit. */
export function typedCoinText(text: string, unit: CoinUnit): string | null {
  if (unit === 'coin' || text.trim() === '') {
    return text;
  }
  const sats = parseAmount(text, unit);
  return sats === null ? null : amountInput(sats, 'coin');
}
