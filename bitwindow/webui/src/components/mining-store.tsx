'use client';

import { useQueryClient } from '@tanstack/react-query';
import { createContext, type ReactNode, useContext, useEffect, useState, useSyncExternalStore } from 'react';
import { PasswordActionDialog } from '@/components/mining-parts';
import { MiningService } from '@/gen/cusf/mainchain/v1/mining_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { receiveAddress, useMiningKind } from '@/lib/mining-queries';
import { keys, useBinaries } from '@/lib/queries';
import { chainHeight, RegtestMiner, type RegtestMinerState } from '@/lib/regtest-miner';
import { useClient } from '@/lib/rpc';

type MiningStore = {
  miner: RegtestMiner;
  state: RegtestMinerState;
  /** True on regtest. */
  regtest: boolean;
  /** True when the enforcer runs. */
  ready: boolean;
  /** Opens the password dialog that mines one block. */
  requestBlock: () => void;
};

const StoreContext = createContext<MiningStore | null>(null);

/** Holds regtest mining for the whole signed-in app, so auto-mine goes on across pages. */
export function MiningProvider({ children }: { children: ReactNode }) {
  const mining = useClient(MiningService);
  const wallet = useClient(WalletManagerService);
  const orchestrator = useClient(OrchestratorService);
  const queryClient = useQueryClient();
  const kind = useMiningKind();
  const binaries = useBinaries();
  const [miner] = useState(
    () =>
      new RegtestMiner({
        mine: async (address, blocks, options) => {
          await mining.generateToAddress({ address, blocks }, options);
        },
        address: () => receiveAddress(wallet),
        mined: () => void queryClient.invalidateQueries({ queryKey: keys.l1 }),
        height: async () => chainHeight((await orchestrator.getSyncStatus({})).mainchain),
      }),
  );
  const state = useSyncExternalStore(miner.subscribe, miner.snapshot, miner.snapshot);
  const [asking, setAsking] = useState(false);
  const regtest = kind === 'regtest';
  const ready = regtest && (binaries.data?.find((b) => b.name === 'enforcer')?.connected ?? false);

  useEffect(() => {
    if (!regtest) {
      miner.stopAutoMine();
    }
  }, [regtest, miner]);
  useEffect(() => () => miner.dispose(), [miner]);

  return (
    <StoreContext.Provider value={{ miner, state, regtest, ready, requestBlock: () => setAsking(true) }}>
      {children}
      {asking && (
        <PasswordActionDialog
          id="mine-block-password"
          title="Find next block"
          action="Find next block"
          failure="Could not mine a block"
          onRun={(options) => miner.mineOne(options)}
          onClose={() => setAsking(false)}
        />
      )}
    </StoreContext.Provider>
  );
}

export function useMiningStore(): MiningStore {
  const store = useContext(StoreContext);
  if (!store) {
    throw new Error('useMiningStore needs a MiningProvider');
  }
  return store;
}
