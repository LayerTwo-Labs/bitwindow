import { Action } from '@/components/modern/parts';
import { buyUrl } from '@/lib/buy';
import { useRouter } from '@/lib/navigation';
import { useReceiveAddress } from '@/lib/wallet-hooks';

/** Opens a swap from BTC to ECX that pays to the L1 address of the wallet. */
export function BuyAction() {
  const router = useRouter();
  const { data: address, isLoading } = useReceiveAddress('l1');
  return (
    <Action
      icon="plus"
      label="Buy"
      loading={isLoading}
      onClick={address ? () => void window.open(buyUrl(address), '_blank', 'noopener,noreferrer') : () => router.push('/receive')}
    />
  );
}
