'use client';

import { useQuery } from '@tanstack/react-query';
import { useMemo } from 'react';
import { errorText } from '@/components/l1-overview';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { type DenialCoin, denialCoin, denialsByOutput } from '@/lib/deniability';
import { pageInMode } from '@/lib/mode';
import { keys, useUtxos, useWallets } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';

const denialKey = (walletId: string) => [...keys.l1, 'denials', walletId];

// A hop that bitwindowd records after the wallet saw its transaction shows at the next read.
const denialRefetchMs = 30_000;

/** The denials that bitwindowd holds for the UTXOs of the active wallet, by "txid:vout". */
export function useDenials() {
  const wallet = useBitwindowdClient(WalletService);
  const wallets = useWallets();
  const walletId = wallets.data?.activeWalletId ?? '';
  const query = useQuery({
    queryKey: denialKey(walletId),
    queryFn: async () => denialsByOutput((await wallet.listUnspent({ walletId })).utxos),
    enabled: walletId !== '' && pageInMode('/deniability'),
    refetchInterval: denialRefetchMs,
  });
  return { ...query, error: wallets.error ?? query.error };
}

/** The wallet UTXOs with their denials, and the state of the two reads. */
export function useDenialCoins(): { coins: DenialCoin[]; coinsRead: boolean; readError: string | null } {
  const utxos = useUtxos();
  const denials = useDenials();
  const coins = useMemo(
    () => (utxos.data && denials.data ? utxos.data.map((u) => denialCoin(u, denials.data)) : []),
    [utxos.data, denials.data],
  );
  const error = utxos.error ?? denials.error;
  return {
    coins,
    coinsRead: utxos.data !== undefined && denials.data !== undefined,
    readError: error ? errorText(error) : null,
  };
}
