'use client';

import { useQuery } from '@tanstack/react-query';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { useClient } from '@/lib/rpc';

export const debugKeys = { core: ['debug', 'core'] };

/** The data directory of Core, "" for its default, and its RPC port. */
export type CoreSetup = { datadir: string; rpcPort: number };

/** The data directory and the RPC port that Core uses. */
export function useCoreSetup() {
  const conf = useClient(BitcoinConfService);
  return useQuery({
    queryKey: debugKeys.core,
    queryFn: async (): Promise<CoreSetup> => {
      const res = await conf.getBitcoinConfig({});
      return { datadir: res.detectedDataDir, rpcPort: res.rpcPort };
    },
    retry: false,
  });
}
