'use client';

import { ConnectError } from '@connectrpc/connect';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useEffect, useState } from 'react';
import { BitcoinService } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import { BitwindowdService, type GetNetworkStatsResponse } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { NodeMode } from '@/gen/walletmanager/v1/walletmanager_pb';
import { addSample, type BandwidthSample, peersLightModeError, sampleMs, statsLightModeError } from '@/lib/network';
import { useNetwork, useNodeMode } from '@/lib/queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';

export const networkKeys = {
  stats: ['p2p', 'stats'],
  statsOnce: ['p2p', 'statsOnce'],
  peers: ['p2p', 'peers'],
  info: ['p2p', 'info'],
  debugInfo: ['p2p', 'debugInfo'],
};

type StatsData = { stats: GetNetworkStatsResponse; history: BandwidthSample[] };

function errorText(err: unknown): string {
  return ConnectError.from(err).rawMessage;
}

/** False in light mode, which runs no local Bitcoin Core. Undefined before the node mode reads. */
function useLocalNode(): boolean | undefined {
  const mode = useNodeMode().data?.mode;
  return mode === undefined ? undefined : mode !== NodeMode.LIGHT;
}

/** The network stats of bitwindowd and the bandwidth history, read every 5 s while a component shows them. */
export function useNetworkStats() {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const queryClient = useQueryClient();
  const local = useLocalNode();
  const query = useQuery({
    queryKey: networkKeys.stats,
    queryFn: async (): Promise<StatsData> => {
      const stats = await bitwindowd.getNetworkStats({});
      const before = queryClient.getQueryData<StatsData>(networkKeys.stats)?.history ?? [];
      return {
        stats,
        history: addSample(before, Date.now(), Number(stats.totalBytesReceived), Number(stats.totalBytesSent)),
      };
    },
    enabled: local === true,
    refetchInterval: sampleMs,
    retry: false,
  });
  const error = local === false ? statsLightModeError : query.error ? errorText(query.error) : null;
  const history = local === false ? [] : (query.data?.history ?? []);
  const last = history.at(-1);
  return {
    stats: local === false ? undefined : query.data?.stats,
    history,
    rxRate: last?.rxRate ?? 0,
    txRate: last?.txRate ?? 0,
    error,
    refetch: query.refetch,
  };
}

/** The peers of Bitcoin Core, read every 5 s while a component shows them. */
export function usePeers() {
  const bitcoin = useClient(BitcoinService);
  const local = useLocalNode();
  const query = useQuery({
    queryKey: networkKeys.peers,
    queryFn: async () => (await bitcoin.getPeerInfo({})).peers,
    enabled: local === true,
    refetchInterval: sampleMs,
    retry: false,
  });
  const error =
    local === false
      ? peersLightModeError
      : query.error
        ? `Could not read the peer list: ${errorText(query.error)}`
        : null;
  return { peers: local === false ? [] : (query.data ?? []), loading: local !== false && query.isPending, error };
}

/** The connection count of Bitcoin Core for the status bar. Null in light mode. */
export function usePeerCount(): number | null {
  const bitcoin = useClient(BitcoinService);
  const local = useLocalNode();
  const query = useQuery({
    queryKey: networkKeys.info,
    queryFn: () => bitcoin.getNetworkInfo({}),
    enabled: local === true,
    refetchInterval: 10_000,
    retry: false,
  });
  return local === true ? (query.data?.connections ?? 0) : null;
}

/** The node info of the Debug Window, read one time. */
export function useDebugInfo() {
  const bitcoin = useClient(BitcoinService);
  const orchestrator = useClient(OrchestratorService);
  return useQuery({
    queryKey: networkKeys.debugInfo,
    queryFn: async () => {
      const [chain, network, mempool] = await Promise.all([
        orchestrator.getMainchainBlockchainInfo({}),
        bitcoin.getNetworkInfo({}),
        orchestrator.getCoreMempoolInfo({}),
      ]);
      return { chain, network, mempool };
    },
    retry: false,
  });
}

/** The network stats of the Debug Window, read one time and on Refresh. */
export function useNetworkStatsOnce() {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  return useQuery({ queryKey: networkKeys.statsOnce, queryFn: () => bitwindowd.getNetworkStats({}), retry: false });
}

/** The time in ms, updated every [ms]. */
export function useNow(ms = 1000): number {
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    const timer = setInterval(() => setNow(Date.now()), ms);
    return () => clearInterval(timer);
  }, [ms]);
  return now;
}

export type Explorer = { network: string; host: string };

/** The slot and the explorer host of the running network, from the network list. Null while it loads. */
export function useExplorer(): Explorer | null {
  const conf = useClient(BitcoinConfService);
  const network = useNetwork();
  const query = useQuery({
    queryKey: ['explorer-host', network.id],
    queryFn: async (): Promise<Explorer | null> => {
      const current = (await conf.listNetworks({})).networks.find((n) => n.isCurrent);
      return current ? { network: current.network, host: current.explorerHost } : null;
    },
    enabled: network.id !== '',
    staleTime: Infinity,
  });
  return query.data ?? null;
}
