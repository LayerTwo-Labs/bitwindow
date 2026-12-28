'use client';

import { skipToken, useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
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

/** The fee and total of a deposit of amountSats to slot. Null amountSats reads nothing. */
export function useDepositPreview(slot: number, address: string, amountSats: bigint | null, feeRateSatVb?: number) {
  const { wallet } = useWallet();
  return useQuery({
    queryKey: [...keys.l1, 'depositPreview', slot, address, amountSats?.toString() ?? null, feeRateSatVb ?? null],
    queryFn:
      wallet && amountSats !== null
        ? () => wallet.previewDeposit(slot, address, amountSats, feeRateSatVb)
        : skipToken,
  });
}

/** Reads again the balances and lists that a move changes. */
function useRefreshMoves() {
  const queryClient = useQueryClient();
  return async () => {
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: keys.l1 }),
      queryClient.invalidateQueries({ queryKey: keys.chains }),
    ]);
  };
}

export type DepositRequest = { slot: number; address: string; amountSats: bigint; feeRateSatVb?: number };

/** Sends a deposit from the wallet to a sidechain address. Gives the L1 txid. */
export function useDepositToSidechain() {
  const { wallet } = useWallet();
  const refresh = useRefreshMoves();
  return useMutation({
    mutationFn: async ({ slot, address, amountSats, feeRateSatVb }: DepositRequest) => {
      if (!wallet) {
        throw new Error('the wallet is not connected');
      }
      return wallet.depositToSidechain(slot, address, amountSats, feeRateSatVb);
    },
    onSuccess: refresh,
  });
}

export type WithdrawRequest = {
  chain: Exclude<ChainId, 'l1'>;
  l1Address: string;
  amountSats: bigint;
  feeSats: bigint;
  mainchainFeeSats: bigint;
};

/** Withdraws coins of a sidechain to an L1 address. Gives the sidechain txid. */
export function useWithdrawFromSidechain() {
  const { wallet } = useWallet();
  const refresh = useRefreshMoves();
  return useMutation({
    mutationFn: async ({ chain, l1Address, amountSats, feeSats, mainchainFeeSats }: WithdrawRequest) => {
      if (!wallet) {
        throw new Error('the wallet is not connected');
      }
      return wallet.withdrawFromSidechain(chain, l1Address, amountSats, feeSats, mainchainFeeSats);
    },
    onSuccess: refresh,
  });
}

export type SendRequest = { to: string; amountSats: bigint; feeRateSatVb?: number };

/** Sends coins of the wallet on chain to an address. Gives the txid. */
export function useWalletSend(chain: ChainId) {
  const { wallet } = useWallet();
  const refresh = useRefreshMoves();
  return useMutation({
    mutationFn: async ({ to, amountSats, feeRateSatVb }: SendRequest) => {
      if (!wallet) {
        throw new Error('the wallet is not connected');
      }
      return wallet.send(chain, to, amountSats, feeRateSatVb);
    },
    onSuccess: refresh,
  });
}
