'use client';

import { Icon } from '@/components/modern/icon';
import { useAppRouter } from '@/lib/app-router';
import { addBalances, balanceNotes, totalSats } from '@/lib/balance';
import { useOpenChainPicker } from '@/lib/chain-picker';
import { drivechainPath } from '@/lib/nav';
import { useWallets } from '@/lib/queries';
import { useMoney } from '@/lib/unit';
import { useWalletBalance } from '@/lib/wallet-hooks';

/** The total of the wallet on L1 and Thunder. A tap opens the chain picker on a phone, else Drivechain. Nothing while the node has no wallet. */
export function AllChainsCard() {
  const router = useAppRouter();
  const openPicker = useOpenChainPicker();
  const { coin } = useMoney();
  const wallets = useWallets();
  const l1 = useWalletBalance('l1');
  const thunder = useWalletBalance('thunder');
  if (wallets.data !== undefined && wallets.data.wallets.length === 0) {
    return null;
  }
  const all = l1.data && (thunder.data || thunder.error) ? addBalances([l1.data, ...(thunder.data ? [thunder.data] : [])]) : null;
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
      <span className="min-w-0 flex-1 truncate text-[16px]">All Chains</span>
      <span className="flex shrink-0 flex-col items-end">
        <span className="text-[16px]">{all === null ? '-' : coin(totalSats(all))}</span>
        {notes.length > 0 && <span className="text-[14px] text-ink-2">{notes.join('  ·  ')}</span>}
      </span>
      <span className="flex h-5 shrink-0 items-center">
        <Icon name="chevronRight" size={14} className="text-ink-2" />
      </span>
    </button>
  );
}
