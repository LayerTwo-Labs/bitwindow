'use client';

import { ConnectError } from '@connectrpc/connect';
import { useQuery } from '@tanstack/react-query';
import { useState } from 'react';
import { useNotifyTx } from '@/components/notifications';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { notifications } from '@/lib/notifications';
import { useNetwork } from '@/lib/queries';
import { useClient } from '@/lib/rpc';

export type GetCoins = { shown: boolean; claiming: boolean; claim: () => Promise<void> };

/** Claims coins from the network faucet. `shown` is false when the network catalog has no faucet. */
export function useGetCoins(): GetCoins {
  const network = useNetwork();
  const wallet = useClient(WalletManagerService);
  const notifyTx = useNotifyTx();
  const [claiming, setClaiming] = useState(false);
  const faucet = useQuery({
    queryKey: ['faucet', network.id],
    queryFn: () => wallet.getFaucet({}),
    enabled: network.id !== '',
    staleTime: Infinity,
  });
  const amount = faucet.data?.amountBtc ?? 0;

  const claim = async () => {
    setClaiming(true);
    try {
      const { txid } = await wallet.claimFaucet({ amountBtc: amount });
      notifyTx(`${amount} ${network.ticker.symbol} is on the way to your wallet`, txid);
    } catch (err) {
      notifications.add({ title: `Failed to claim from faucet: ${ConnectError.from(err).rawMessage}`, content: '', kind: 'error' });
    } finally {
      setClaiming(false);
    }
  };

  return { shown: Boolean(faucet.data?.available) && amount > 0, claiming, claim };
}
