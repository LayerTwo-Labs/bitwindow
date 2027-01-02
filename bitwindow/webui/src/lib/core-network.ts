import { useQuery } from '@tanstack/react-query';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { explorerAddressUrl, explorerTxUrl } from '@/lib/checks';
import { useNetwork } from '@/lib/queries';
import { useClient } from '@/lib/rpc';

export const coreNetworkKeys = {
  info: (networkId: string) => ['coreNetworkInfo', networkId],
  explorer: (networkId: string) => ['coreExplorer', networkId],
};

/** The Core settings of the running network that hold no secret. */
export function useCoreNetworkInfo() {
  const network = useNetwork();
  const conf = useClient(BitcoinConfService);
  return useQuery({
    queryKey: coreNetworkKeys.info(network.id),
    queryFn: () => conf.getBitcoinNetworkInfo({}),
    enabled: network.id !== '',
  });
}

export type Explorer = { tx: (txid: string) => string; address: (address: string) => string };

/** The network picker row of the running network. Null when no row is current. */
export function useCurrentNetworkRow() {
  const network = useNetwork();
  const conf = useClient(BitcoinConfService);
  return useQuery({
    queryKey: coreNetworkKeys.explorer(network.id),
    queryFn: async () => (await conf.listNetworks({})).networks.find((n) => n.isCurrent) ?? null,
    enabled: network.id !== '',
    staleTime: Infinity,
  });
}

/** The block explorer of the running network. Undefined while it loads. */
export function useExplorer(): Explorer | undefined {
  const row = useCurrentNetworkRow().data;
  if (!row) {
    return undefined;
  }
  return {
    tx: (txid) => explorerTxUrl(txid, row.network, row.explorerHost),
    address: (address) => explorerAddressUrl(address, row.network, row.explorerHost),
  };
}

/** The key of a signet challenge: the hash of a P2WPKH challenge, else the whole script. */
export function signetKey(challenge: string): string {
  return challenge.length === 44 && challenge.startsWith('0014') ? challenge.slice(4) : challenge;
}

/** The text of the signet Mining tab: the server that signs each block, and a short form of its key. */
export function signetMiningText(addnodes: string[], challenge: string): string {
  const server = addnodes.at(-1) ?? 'an unknown server';
  const key = signetKey(challenge);
  const shortKey = key.length > 12 ? `${key.slice(0, 8)}…${key.slice(-4)}` : key;
  return `On Signet, you cannot mine. Mining is done by a server located at ${server}, which signs blocks using key ${shortKey}.`;
}
