'use client';

import { useQuery } from '@tanstack/react-query';
import { useSyncExternalStore } from 'react';
import { BitwindowdService, MiningPoolWindow } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { type HashrateRange, StratumService, TargetKind } from '@/gen/stratum/v1/stratum_pb';
import { type MiningKind, miningKind } from '@/lib/mining';
import { keys, useNetwork } from '@/lib/queries';
import type { Client } from '@connectrpc/connect';
import { AddressType, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useBitwindowdClient, useClient } from '@/lib/rpc';

export const miningKeys = {
  slot: (id: string) => ['mining', 'slot', id],
  stratum: ['mining', 'stratum'],
  status: ['mining', 'stratum', 'status'],
  targets: ['mining', 'stratum', 'targets'],
  history: (range: HashrateRange) => ['mining', 'stratum', 'history', range],
  poolBlocks: ['mining', 'stratum', 'poolBlocks'],
  pools: (window: MiningPoolWindow) => ['mining', 'pools', window],
};

const statusPollMs = 2000;
const poolsPollMs = 30_000;

/** The Mining tab of the running network, from its slot in the network list. Undefined while it loads. */
export function useMiningKind(): MiningKind | undefined {
  const network = useNetwork();
  const conf = useClient(BitcoinConfService);
  const slot = useQuery({
    queryKey: miningKeys.slot(network.id),
    queryFn: async () => {
      const res = await conf.listNetworks({});
      return res.networks.find((n) => n.isCurrent)?.network ?? '';
    },
    enabled: network.id !== '',
    staleTime: Infinity,
  });
  return slot.data === undefined ? undefined : miningKind(slot.data);
}

export function useStratumStatus(enabled = true) {
  const stratum = useClient(StratumService);
  return useQuery({
    queryKey: miningKeys.status,
    queryFn: () => stratum.getStratumStatus({}),
    refetchInterval: statusPollMs,
    enabled,
  });
}

export function useStratumTargets(enabled = true) {
  const stratum = useClient(StratumService);
  return useQuery({
    queryKey: miningKeys.targets,
    queryFn: async () => (await stratum.listTargets({})).pools,
    refetchInterval: statusPollMs,
    enabled,
  });
}

export function useHashrateHistory(range: HashrateRange, enabled: boolean) {
  const stratum = useClient(StratumService);
  return useQuery({
    queryKey: miningKeys.history(range),
    queryFn: () => stratum.getHashrateHistory({ range }),
    refetchInterval: statusPollMs,
    enabled,
  });
}

/** The blocks the upstream pool found. Off for a solo target. */
export function usePoolBlocks(kind: TargetKind | undefined) {
  const stratum = useClient(StratumService);
  return useQuery({
    queryKey: miningKeys.poolBlocks,
    queryFn: () => stratum.listPoolBlocks({}),
    refetchInterval: statusPollMs,
    enabled: kind === TargetKind.POOL || kind === TargetKind.CUSTOM,
  });
}

/** Which pools mined the recent blocks of a window. */
export function useMiningPools(window: MiningPoolWindow) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  return useQuery({
    queryKey: miningKeys.pools(window),
    queryFn: () => bitwindowd.listMiningPools({ window }),
    refetchInterval: poolsPollMs,
  });
}

let poolWindow = MiningPoolWindow.MINING_POOL_WINDOW_24H;
const windowListeners = new Set<() => void>();

/** The window of the pool shares, shared by the Pools tab and the "Mine to" picker. */
export function usePoolWindow(): [MiningPoolWindow, (window: MiningPoolWindow) => void] {
  const window = useSyncExternalStore(
    (listener) => {
      windowListeners.add(listener);
      return () => windowListeners.delete(listener);
    },
    () => poolWindow,
    () => poolWindow,
  );
  return [
    window,
    (next) => {
      poolWindow = next;
      for (const listener of windowListeners) {
        listener();
      }
    },
  ];
}

/** The address the Receive page shows: the current one of the first receive type of the active wallet. */
export async function receiveAddress(wallet: Client<typeof WalletManagerService>): Promise<string> {
  const list = await wallet.listWallets({});
  const active = list.wallets.find((w) => w.id === list.activeWalletId);
  const type = active?.receiveAddressTypes[0] ?? AddressType.SEGWIT;
  return (await wallet.getNewAddress({ addressType: type })).address;
}

/** The address of receiveAddress, read again when the wallet changes. */
export function useReceiveAddress() {
  const wallet = useClient(WalletManagerService);
  return useQuery({ queryKey: [...keys.addresses, 'mining'], queryFn: () => receiveAddress(wallet) });
}
