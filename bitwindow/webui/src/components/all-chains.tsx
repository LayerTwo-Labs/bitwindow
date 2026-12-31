'use client';

import { Icon } from '@/components/modern/icon';
import { useAppRouter } from '@/lib/app-router';
import { balanceNotes, totalSats } from '@/lib/balance';
import { useChainBalances } from '@/lib/chain-balances';
import { useOpenChainPicker } from '@/lib/chain-picker';
import { drivechainPath } from '@/lib/nav';
import { useWallets } from '@/lib/queries';
import { useMoney } from '@/lib/unit';

/** The total of the wallet on every chain, the same sum as the chain picker. A tap opens the chain picker on a phone, else Drivechain. Nothing while the node has no wallet. */
export function AllChainsCard() {
  const router = useAppRouter();
  const openPicker = useOpenChainPicker();
  const { coin } = useMoney();
  const wallets = useWallets();
  const { all } = useChainBalances();
  if (wallets.data !== undefined && wallets.data.wallets.length === 0) {
    return null;
  }
  const notes = all ? balanceNotes(all, coin, 'unconfirmed') : [];
  return (
    <button
      type="button"
      onClick={openPicker ?? (() => router.push(drivechainPath))}
      className="flex w-full items-start gap-3 rounded-[20px] bg-surface p-5 text-left leading-[1.25] hover:brightness-[0.98]"
    >
      <span className="flex h-5 shrink-0 items-center">
        <Icon name="layers" size={20} />
      </span>
      <span className="shrink-0 text-[16px]">All Chains</span>
      <span className="flex min-w-0 flex-1 flex-col items-end text-right">
        <span className="text-[16px]">{all === null ? '-' : coin(totalSats(all))}</span>
        {notes.length > 0 && <span className="text-[13px] text-ink-2">{notes.join('  ·  ')}</span>}
      </span>
      <span className="flex h-5 shrink-0 items-center">
        <Icon name="chevronRight" size={14} className="text-ink-2" />
      </span>
    </button>
  );
}
