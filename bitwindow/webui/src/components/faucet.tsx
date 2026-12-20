'use client';

import { ConnectError } from '@connectrpc/connect';
import { useQuery } from '@tanstack/react-query';
import { useState } from 'react';
import { useNotifyTx } from '@/components/notifications';
import { Button } from '@/components/ui';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useNetwork } from '@/lib/queries';
import { useClient } from '@/lib/rpc';

export type GetCoins = { shown: boolean; claiming: boolean; error: string | null; claim: () => Promise<void> };

/** Claims coins from the network faucet. `shown` is false when the network catalog has no faucet. */
export function useGetCoins(): GetCoins {
  const network = useNetwork();
  const wallet = useClient(WalletManagerService);
  const notifyTx = useNotifyTx();
  const [claiming, setClaiming] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const faucet = useQuery({
    queryKey: ['faucet', network.id],
    queryFn: () => wallet.getFaucet({}),
    enabled: network.id !== '',
    staleTime: Infinity,
  });
  const amount = faucet.data?.amountBtc ?? 0;

  const claim = async () => {
    setClaiming(true);
    setError(null);
    try {
      const { txid } = await wallet.claimFaucet({ amountBtc: amount });
      notifyTx(`${amount} ${network.ticker.symbol} is on the way to your wallet`, txid);
    } catch (err) {
      setError(`Failed to claim from faucet: ${ConnectError.from(err).rawMessage}`);
    } finally {
      setClaiming(false);
    }
  };

  return { shown: Boolean(faucet.data?.available) && amount > 0, claiming, error, claim };
}

export function GetCoinsButton({ coins }: { coins: GetCoins }) {
  if (!coins.shown) {
    return null;
  }
  return (
    <Button variant="secondary" disabled={coins.claiming} onClick={coins.claim}>
      {coins.claiming ? 'Claiming' : 'Get Coins'}
    </Button>
  );
}
