'use client';

import { useQueries } from '@tanstack/react-query';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { addBalances } from '@/lib/balance';
import { sidechainShown } from '@/lib/mode';
import { keys, useBinaries, useNetwork, useSlots, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { binaryTypeOf, railChains, railFilter, sidechainsOnNetwork } from '@/lib/sidechains';
import type { WalletBalance } from '@/lib/wallet/types';
import { useWalletBalance } from '@/lib/wallet-hooks';

/** The balance of the open wallet on each chain, and their sum. all is null until each read ends. */
export type ChainBalances = {
  l1: WalletBalance | undefined;
  /** By binary name: Thunder, and each other running sidechain of a wallet with keys. */
  sidechains: ReadonlyMap<string, WalletBalance | undefined>;
  all: WalletBalance | null;
};

/** The balances of the open wallet on L1, Thunder and each other running sidechain. */
export function useChainBalances(): ChainBalances {
  const network = useNetwork();
  const binaries = useBinaries().data ?? null;
  const slots = useSlots().data;
  const wallets = useWallets().data;
  const orchestrator = useClient(OrchestratorService);
  const l1 = useWalletBalance('l1');
  const thunder = useWalletBalance('thunder');
  const watchOnly = wallets?.wallets.find((w) => w.id === wallets.activeWalletId)?.watchOnly === true;
  const others =
    sidechainsOnNetwork(network.id) && !watchOnly
      ? railChains(binaries, '', railFilter(network.id, slots))
          .yours.map((b) => b.name)
          .filter((name) => name !== 'thunder')
      : [];
  const results = useQueries({
    queries: others.map((name) => {
      const type = binaryTypeOf(name);
      return {
        queryKey: [...keys.chain(name), 'balance'],
        queryFn: () => orchestrator.getSidechainBalance({ sidechain: type ?? undefined }),
        enabled: type !== null,
      };
    }),
  });
  const thunderShown = sidechainShown('thunder');
  const sidechains = new Map<string, WalletBalance | undefined>(thunderShown ? [['thunder', thunder.data]] : []);
  let settled = l1.data !== undefined && (!thunderShown || thunder.data !== undefined || thunder.error !== null);
  others.forEach((name, i) => {
    const r = results[i];
    sidechains.set(name, r.data ? { confirmedSats: r.data.confirmedSats, pendingSats: r.data.pendingSats, maturingSats: 0n } : undefined);
    settled &&= r.data !== undefined || r.error !== null || binaryTypeOf(name) === null;
  });
  const all =
    settled && l1.data
      ? addBalances([l1.data, ...[...sidechains.values()].flatMap((b) => (b ? [b] : []))])
      : null;
  return { l1: l1.data, sidechains, all };
}
