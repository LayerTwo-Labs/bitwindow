'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { createContext, type ReactNode, useContext, useEffect, useState, useSyncExternalStore } from 'react';
import { errorText } from '@/components/l1-overview';
import { ConsolidationService } from '@/gen/consolidation/v1/consolidation_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { ConsolidationRuns } from '@/lib/consolidation-runs';
import { keys, useNetwork, useWallets } from '@/lib/queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';

const StoreContext = createContext<ConsolidationRuns | null>(null);

/** Raw wallet history entries. */
export function useTransactionEntries(enabled: boolean) {
  const wallet = useClient(WalletManagerService);
  return useQuery({
    queryKey: [...keys.txs, 'entries'],
    queryFn: async () => (await wallet.listTransactions({ count: 0x7fffffff })).transactions,
    enabled,
  });
}

/** Holds the consolidation runs for the whole signed-in app, so a run goes on across pages. */
export function ConsolidationProvider({ children }: { children: ReactNode }) {
  const wallet = useClient(WalletManagerService);
  const bitwindowd = useBitwindowdClient(ConsolidationService);
  const queryClient = useQueryClient();
  const [store] = useState(
    () =>
      new ConsolidationRuns({
        listRuns: async (walletId) => (await bitwindowd.listRuns({ walletId })).runs,
        replaceRuns: async (walletId, runs, options) => (await bitwindowd.replaceRuns({ walletId, runs }, options)).ids,
        saveRun: async (run, options) => {
          await bitwindowd.saveRun({ run }, options);
        },
        newAddress: async (walletId, addressType) =>
          (await wallet.getNewAddress({ walletId, addressType, fresh: true })).address,
        send: async (input, options) =>
          (
            await wallet.sendTransaction(
              {
                walletId: input.walletId,
                destinations: { [input.address]: input.amountSats },
                feeRateSatPerVbyte: input.feeRate,
                subtractFeeFromAmount: true,
                requiredInputs: input.inputs,
              },
              options,
            )
          ).txid,
        details: (walletId, txid) => wallet.getTransactionDetails({ walletId, txid }),
        sendAgain: async (walletId, txid, options) => {
          await wallet.sendAgain({ walletId, txid }, options);
        },
        coinsChanged: async () => {
          await queryClient.invalidateQueries({ queryKey: keys.frozen });
          await queryClient.invalidateQueries({ queryKey: keys.utxos });
        },
        historyChanged: () => queryClient.invalidateQueries({ queryKey: keys.txs }),
        errorText,
      }),
  );
  const network = useNetwork();
  const walletId = useWallets().data?.activeWalletId || null;
  useEffect(() => {
    if (network.id !== '') {
      store.setContext(network.id, walletId);
    }
  }, [store, network.id, walletId]);
  useSyncExternalStore(store.subscribe, store.snapshot, store.snapshot);
  const entries = useTransactionEntries(store.tracksHistory);
  useEffect(() => {
    if (entries.data) {
      store.setHistory(entries.data);
    }
  }, [store, entries.data]);
  return <StoreContext.Provider value={store}>{children}</StoreContext.Provider>;
}

/** The consolidation runs. A component that calls it renders again on each change. */
export function useConsolidationRuns(): ConsolidationRuns {
  const store = useContext(StoreContext);
  if (!store) {
    throw new Error('useConsolidationRuns needs a ConsolidationProvider');
  }
  useSyncExternalStore(store.subscribe, store.snapshot, store.snapshot);
  return store;
}
