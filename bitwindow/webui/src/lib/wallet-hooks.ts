'use client';

import { skipToken, useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { useMemo, useSyncExternalStore } from 'react';
import { publicMode } from '@/lib/mode';
import { keys } from '@/lib/queries';
import { useNodeTransports, usePublicSession } from '@/lib/rpc';
import { type ChainId, connectNodeWallet, type Wallet } from '@/lib/wallet';
import type { DepositChain, DepositOutput } from '@/lib/wallet/types';

const walletKey = ['l1', 'wallet'] as const;

/** The cache prefix that the sync stream refreshes when chain moves. */
function chainKey(chain: ChainId): readonly string[] {
  return chain === 'l1' ? keys.l1 : keys.chain(chain);
}

type WalletResult = { wallet?: Wallet; error: Error | null };

function useNodeWallet(): WalletResult {
  const transports = useNodeTransports();
  const query = useQuery({
    queryKey: walletKey,
    queryFn: () => connectNodeWallet(transports),
    staleTime: Infinity,
  });
  return { wallet: query.data, error: query.error };
}

function useBrowserWallet(): WalletResult {
  const session = usePublicSession();
  const state = useSyncExternalStore(session.subscribe, session.snapshot, session.snapshot);
  return {
    wallet: state.status === 'open' ? state.wallet : undefined,
    error: state.status === 'failed' ? state.error : null,
  };
}

/**
 * The wallet that the wallet pages read and spend from: the node wallet, or the browser wallet in public mode.
 * Undefined while it connects.
 */
export const useWallet: () => WalletResult = publicMode ? useBrowserWallet : useNodeWallet;

function useBrowserThunderAddresses(): ReadonlySet<string> | null {
  const session = usePublicSession();
  const state = useSyncExternalStore(session.subscribe, session.snapshot, session.snapshot);
  const wallet = state.status === 'open' ? state.wallet : null;
  const txs = useWalletTransactions('thunder');
  return useMemo(() => (wallet && txs.data ? new Set(wallet.thunderAddresses()) : null), [wallet, txs.data]);
}

/** The Thunder addresses of the browser wallet, read again with its Thunder history. Null in node mode. */
export const useOwnThunderAddresses: () => ReadonlySet<string> | null = publicMode ? useBrowserThunderAddresses : () => null;

/** The deposit outputs of a chain with the L1 tip they mature against. */
export type DepositOutputs = { outputs: DepositOutput[]; l1Tip: number };

function useBrowserDepositOutputs(chain: DepositChain): DepositOutputs | null {
  const session = usePublicSession();
  const state = useSyncExternalStore(session.subscribe, session.snapshot, session.snapshot);
  const wallet = state.status === 'open' ? state.wallet : null;
  const query = useQuery({
    queryKey: [...keys.chain(chain), 'depositOutputs'],
    queryFn: wallet ? () => ({ outputs: wallet.depositOutputs(chain), l1Tip: wallet.tipHeight('l1') }) : skipToken,
  });
  return query.data ?? null;
}

/** The deposit outputs of the browser wallet on chain. Null in node mode, where the node gives no deposit outputs. */
export const useDepositOutputs: (chain: DepositChain) => DepositOutputs | null = publicMode
  ? useBrowserDepositOutputs
  : () => null;

/** The balance of the wallet on chain. */
export function useWalletBalance(chain: ChainId) {
  const { wallet } = useWallet();
  return useQuery({
    queryKey: [...chainKey(chain), 'walletBalance', chain],
    queryFn: wallet ? () => wallet.balance(chain) : skipToken,
  });
}

/** The transactions of the wallet on chain, the newest first. */
export function useWalletTransactions(chain: ChainId) {
  const { wallet } = useWallet();
  return useQuery({
    queryKey: [...chainKey(chain), 'walletTxs', chain],
    queryFn: wallet ? () => wallet.transactions(chain) : skipToken,
  });
}

/** The unspent coins of the wallet on a sidechain. */
export function useWalletCoins(chain: Exclude<ChainId, 'l1'>) {
  const { wallet } = useWallet();
  return useQuery({
    queryKey: [...keys.l1, 'walletCoins', chain],
    queryFn: wallet ? () => wallet.coins(chain) : skipToken,
  });
}

/** The cache key of useReceiveAddress. A new address goes there with setQueryData. */
export function receiveAddressKey(chain: ChainId) {
  return [...chainKey(chain), 'receiveAddress', chain] as const;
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
