'use client';

import { useRouter } from 'next/navigation';
import { Icon } from '@/components/modern/icon';
import { useMoney } from '@/components/news-parts';
import { drivechainPath } from '@/lib/nav';
import { useWallets } from '@/lib/queries';
import { useWalletBalance } from '@/lib/wallet-hooks';

/** The total of the wallet on L1 and Thunder. A tap opens Drivechain. Nothing while the node has no wallet. */
export function AllChainsCard() {
  const router = useRouter();
  const { coin } = useMoney();
  const wallets = useWallets();
  const l1 = useWalletBalance('l1');
  const thunder = useWalletBalance('thunder');
  if (wallets.data !== undefined && wallets.data.wallets.length === 0) {
    return null;
  }
  const total = l1.data && (thunder.data || thunder.error) ? l1.data.confirmedSats + (thunder.data?.confirmedSats ?? 0n) : null;
  return (
    <button
      type="button"
      onClick={() => router.push(drivechainPath)}
      className="flex w-full items-center gap-3 rounded-[20px] bg-surface p-5 text-left hover:brightness-[0.98]"
    >
      <Icon name="layers" size={20} />
      <span className="min-w-0 flex-1 truncate text-[16px]">All Chains</span>
      <span className="shrink-0 text-[16px]">{total === null ? '-' : coin(total)}</span>
      <Icon name="chevronRight" size={14} className="shrink-0 text-ink-2" />
    </button>
  );
}
