'use client';

import { AmountField } from '@/components/modern/field';
import { Icon } from '@/components/modern/icon';
import { Amount } from '@/components/modern/parts';
import type { Ticker } from '@/lib/ticker';
import {
  amountInput,
  type CoinUnit,
  formatAmount,
  type Money,
  otherUnit,
  parseAmount,
  storeUnit,
  useCoinUnit,
  useMoney,
  useMoneyOf,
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

/** sats at the end of a row in the unit of the app, with the symbol under it. signed puts "+" before a gain. */
export function CoinAmount({ sats, signed = false, className }: { sats: bigint | number; signed?: boolean; className?: string }) {
  const money = useMoney();
  return <Amount value={signed ? money.signed(sats) : money.bare(sats)} detail={money.symbol} className={className} />;
}

/** sats in the other unit of the app, with the switch. */
export function OtherUnit({ sats, ticker }: { sats: bigint; ticker: Ticker }) {
  const unit = useCoinUnit();
  return <UnitSwitch text={formatAmount(sats, otherUnit(unit), ticker)} />;
}

/** The props of a field that takes coin text, such as "0.25", typed in the unit of money. */
export type UnitInput = { value: string; onChange: (text: string) => void; symbol: string; inputMode: 'decimal' | 'numeric' };

/** value and onChange hold coin text, so the amount stays the same when the unit changes. */
export function unitInput(money: Money, value: string, onChange: (coin: string) => void): UnitInput {
  const sats = parseAmount(value, 'coin');
  return {
    value: money.unit === 'coin' || sats === null ? value : amountInput(sats, money.unit),
    onChange: (text) => {
      const coin = typedCoinText(text, money.unit);
      if (coin !== null) {
        onChange(coin);
      }
    },
    symbol: money.symbol,
    inputMode: money.unit === 'coin' ? 'decimal' : 'numeric',
  };
}

/** The large coin amount at the top of a form, typed in the unit of the app, with the other unit and Max under it. */
export function CoinAmountField({
  value,
  onChange,
  ticker,
  onMax,
  label,
}: {
  /** Coin text, such as "0.25". */
  value: string;
  onChange: (value: string) => void;
  ticker: Ticker;
  onMax?: (() => void) | null;
  label?: string;
}) {
  const input = unitInput(useMoneyOf(ticker), value, onChange);
  return (
    <AmountField
      value={input.value}
      onChange={input.onChange}
      unit={input.symbol}
      other={<OtherUnit sats={parseAmount(value, 'coin') ?? 0n} ticker={ticker} />}
      onMax={onMax}
      label={label}
    />
  );
}

/** The coin text of text typed in unit, or null for text that is no amount in the subunit. */
export function typedCoinText(text: string, unit: CoinUnit): string | null {
  if (unit === 'coin' || text.trim() === '') {
    return text;
  }
  const sats = parseAmount(text, unit);
  return sats === null ? null : amountInput(sats, 'coin');
}
