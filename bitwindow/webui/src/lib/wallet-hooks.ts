'use client';

import { skipToken, useQuery } from '@tanstack/react-query';
import { keys } from '@/lib/queries';
import { useNodeTransports } from '@/lib/rpc';
import { type ChainId, connectNodeWallet, type Wallet } from '@/lib/wallet';

const walletKey = ['l1', 'wallet'] as const;

/** The wallet that the wallet pages read and spend from. Undefined while it connects. */
export function useWallet(): { wallet?: Wallet; error: Error | null } {
  const transports = useNodeTransports();
  const query = useQuery({
    queryKey: walletKey,
    queryFn: () => connectNodeWallet(transports),
    staleTime: Infinity,
  });
  return { wallet: query.data, error: query.error };
}

/** The balance of the wallet on chain. */
export function useWalletBalance(chain: ChainId) {
  const { wallet } = useWallet();
  return useQuery({
    queryKey: [...keys.l1, 'walletBalance', chain],
    queryFn: wallet ? () => wallet.balance(chain) : skipToken,
  });
}

/** The transactions of the wallet on chain, the newest first. */
export function useWalletTransactions(chain: ChainId) {
  const { wallet } = useWallet();
  return useQuery({
    queryKey: [...keys.l1, 'walletTxs', chain],
    queryFn: wallet ? () => wallet.transactions(chain) : skipToken,
  });
}

/** The cache key of useReceiveAddress. A new address goes there with setQueryData. */
export function receiveAddressKey(chain: ChainId) {
  return [...keys.l1, 'receiveAddress', chain] as const;
}

/** A new receive address of the wallet on chain. */
export function useReceiveAddress(chain: ChainId) {
  const { wallet } = useWallet();
  return useQuery({
    queryKey: receiveAddressKey(chain),
    queryFn: wallet ? () => wallet.receiveAddress(chain) : skipToken,
    staleTime: Infinity,
  });
}
