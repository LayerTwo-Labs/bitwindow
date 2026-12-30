'use client';

import { Icon } from '@/components/modern/icon';
import { IconCircle } from '@/components/modern/parts';
import { maturingText } from '@/lib/deposit-maturity';

/** The Home card of a deposit that the sidechain does not let spend yet. A tap opens its receipt. */
export function MaturingDepositCard({
  amount,
  blocks,
  blockSeconds,
  onOpen,
}: {
  amount: string;
  blocks: number;
  /** The mean seconds between L1 blocks. Null uses the mainchain block time. */
  blockSeconds: number | null;
  onOpen: () => void;
}) {
  return (
    <button
      type="button"
      onClick={onOpen}
      className="flex w-full items-center gap-3 rounded-[20px] bg-surface px-5 py-4 text-left leading-[1.25] hover:brightness-[0.98]"
    >
      <IconCircle icon="hourglass" />
      <span className="flex min-w-0 flex-1 flex-col gap-0.5">
        <span className="text-[16px]">Deposit maturing</span>
        <span className="text-[14px] text-ink-2">{maturingText(amount, blocks, blockSeconds)}</span>
      </span>
      <Icon name="chevronRight" size={14} className="shrink-0 text-ink-2" />
    </button>
  );
}
