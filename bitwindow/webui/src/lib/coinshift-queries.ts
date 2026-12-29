'use client';

import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { useEffect, useRef } from 'react';
import { CoinShiftService, type Swap } from '@/gen/coinshift/v1/coinshift_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { acceptWindow, type LocalSwaps, type SwapBook, withLocal } from '@/lib/coinshift';
import { keys, useNetwork, useSync } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { sideFeeSats } from '@/lib/sidechains';

/** The query key of a Coinshift read. A new Coinshift block refreshes every one. */
export const coinshiftKey = (...rest: unknown[]) => [...keys.chain('coinshift'), ...rest];

const bookKey = coinshiftKey('swaps');

/** The swap writes of this browser. A refresh of the Coinshift reads keeps them. */
const localKey = ['coinshiftLocal'];
const noLocal: LocalSwaps = { accepts: new Map(), payments: new Map(), cancels: new Map() };

/** The fee of a swap transaction on Coinshift. */
export const swapFeeSats = sideFeeSats;

export function useCoinshift() {
  return useClient(CoinShiftService);
}

/** The swaps, the tips and the wallet addresses. A new L1 block reads them again, for the payment confirmations. */
export function useSwapBook() {
  const client = useCoinshift();
  const queryClient = useQueryClient();
  const network = useNetwork().id;
  const local = useQuery({ queryKey: localKey, queryFn: () => noLocal, staleTime: Infinity, gcTime: Infinity });
  const l1 = useSync().data?.mainchain?.blocks ?? null;
  const last = useRef<bigint | number | null>(null);
  useEffect(() => {
    if (last.current !== null && l1 !== last.current) {
      void queryClient.invalidateQueries({ queryKey: bookKey });
    }
    last.current = l1;
  }, [l1, queryClient]);
  const sent = local.data;
  const window = acceptWindow(network);
  return useQuery({
    queryKey: bookKey,
    select: (book: SwapBook) => (sent && sent !== noLocal ? withLocal(book, sent, window) : book),
    queryFn: async (): Promise<SwapBook> => {
      const [list, addresses] = await Promise.all([client.listSwaps({}), client.getWalletAddresses({})]);
      return {
        swaps: list.swaps,
        sidechainHeight: list.sidechainHeight,
        mainchainHeight: list.mainchainHeight,
        mine: new Set(addresses.addresses),
        reserving: new Set(),
      };
    },
  });
}

/** The ECX that the wallet can spend. */
export function useCoinshiftBalance() {
  const client = useCoinshift();
  return useQuery({
    queryKey: coinshiftKey('swapBalance'),
    queryFn: () => client.getBalance({}),
  });
}

function useRefreshSwaps() {
  const queryClient = useQueryClient();
  return () =>
    Promise.all([
      queryClient.invalidateQueries({ queryKey: keys.chain('coinshift') }),
      queryClient.invalidateQueries({ queryKey: keys.l1 }),
    ]);
}

export function useCreateSwap() {
  const client = useCoinshift();
  const wallet = useClient(WalletManagerService);
  const refresh = useRefreshSwaps();
  return useMutation({
    mutationFn: async ({ l2AmountSats, l1AmountSats, requiredConfirmations }: { l2AmountSats: bigint; l1AmountSats: bigint; requiredConfirmations: number }) => {
      const { address } = await wallet.getNewAddress({});
      return client.createSwap({ l1RecipientAddress: address, l1AmountSats, l2AmountSats, requiredConfirmations, feeSats: swapFeeSats });
    },
    onSuccess: refresh,
  });
}

export function useAcceptSwap() {
  const client = useCoinshift();
  const queryClient = useQueryClient();
  const refresh = useRefreshSwaps();
  return useMutation({
    mutationFn: async ({ swap, sentAt }: { swap: Swap; sentAt: number }) => {
      const res = await client.acceptSwap({ swapId: swap.id, feeSats: swapFeeSats });
      queryClient.setQueryData<LocalSwaps>(localKey, (old = noLocal) => ({
        ...old,
        accepts: new Map(old.accepts).set(swap.id, { claimerAddress: res.claimerAddress, sentAt }),
      }));
      return res;
    },
    onSuccess: refresh,
  });
}

export function useCancelSwap() {
  const client = useCoinshift();
  const queryClient = useQueryClient();
  const refresh = useRefreshSwaps();
  return useMutation({
    mutationFn: async ({ swap, sentAt }: { swap: Swap; sentAt: number }) => {
      const res = await client.cancelSwap({ swapId: swap.id });
      queryClient.setQueryData<LocalSwaps>(localKey, (old = noLocal) => ({ ...old, cancels: new Map(old.cancels).set(swap.id, sentAt) }));
      return res;
    },
    onSuccess: refresh,
  });
}

export function useClaimSwap() {
  const client = useCoinshift();
  const refresh = useRefreshSwaps();
  return useMutation({
    mutationFn: (swap: Swap) => {
      if (swap.payment === undefined) {
        throw new Error('the swap has no L1 payment');
      }
      return client.claimSwap({ swapId: swap.id, l1Txid: swap.payment.txid, claimerAddress: swap.payment.claimerAddress });
    },
    onSuccess: refresh,
  });
}

/** The L1 payment of a reserved swap: one output to the swap address, and the commitment. */
function usePaymentRequest(swap: Swap | null) {
  const client = useCoinshift();
  const claimer = swap?.reservation?.claimerAddress ?? '';
  return useQuery({
    queryKey: coinshiftKey('commitment', swap?.id ?? '', claimer),
    queryFn: async () => {
      if (swap === null) {
        throw new Error('no swap');
      }
      const { opReturnHex } = await client.getSwapPaymentCommitment({ swapId: swap.id, claimerAddress: claimer });
      return { destinations: { [swap.l1RecipientAddress]: swap.l1AmountSats }, opReturnHex };
    },
    enabled: swap !== null && claimer !== '',
    staleTime: Infinity,
  });
}

/** The fee of the L1 payment of a reserved swap at the fee rate `feeRate`. */
export function usePaymentPreview(swap: Swap | null, feeRate: number) {
  const wallet = useClient(WalletManagerService);
  const request = usePaymentRequest(swap);
  return useQuery({
    queryKey: [...keys.l1, 'previewSend', 'swap', swap?.id ?? '', feeRate],
    queryFn: async () => {
      if (!request.data) {
        throw new Error('no payment request');
      }
      return wallet.previewSend({ ...request.data, feeRateSatPerVbyte: feeRate });
    },
    enabled: request.data !== undefined,
  });
}

export function usePaySwap() {
  const client = useCoinshift();
  const queryClient = useQueryClient();
  const wallet = useClient(WalletManagerService);
  const refresh = useRefreshSwaps();
  return useMutation({
    mutationFn: async ({ swap, feeRate }: { swap: Swap; feeRate: number }) => {
      const claimerAddress = swap.reservation?.claimerAddress ?? '';
      const { opReturnHex } = await client.getSwapPaymentCommitment({ swapId: swap.id, claimerAddress });
      const { txid } = await wallet.sendTransaction({
        destinations: { [swap.l1RecipientAddress]: swap.l1AmountSats },
        feeRateSatPerVbyte: feeRate,
        opReturnHex,
      });
      queryClient.setQueryData<LocalSwaps>(localKey, (old = noLocal) => ({
        ...old,
        payments: new Map(old.payments).set(swap.id, { txid, claimerAddress }),
      }));
      await client.setSwapPayment({ swapId: swap.id, l1Txid: txid, claimerAddress });
      return txid;
    },
    onSuccess: refresh,
  });
}
