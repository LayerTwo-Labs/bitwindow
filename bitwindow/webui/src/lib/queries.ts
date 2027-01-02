import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useRef, useState } from 'react';
import { ValidatorService } from '@/gen/cusf/mainchain/v1/validator_pb';
import { DrivechainService, type ListSidechainsResponse_Sidechain } from '@/gen/drivechain/v1/drivechain_pb';
import { type BinaryStatusMsg, type GetSyncStatusResponse, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { type GetBalanceResponse, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { groupTransactions } from '@/lib/l1';
import { publicMode } from '@/lib/mode';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import { type DownloadProgress, sidechainName } from '@/lib/sidechains';
import { useStream } from '@/lib/stream';
import { holdSynced } from '@/lib/sync';
import { tickerForNetwork } from '@/lib/ticker';

export const keys = {
  network: ['network'],
  balance: ['l1', 'balance'],
  l1: ['l1'],
  txs: ['l1', 'txs'],
  utxos: ['l1', 'utxos'],
  frozen: ['l1', 'frozen'],
  depositTotals: ['l1', 'depositTotals'],
  addresses: ['l1', 'addresses'],
  wallets: ['wallets'],
  walletStatus: ['walletStatus'],
  nodeMode: ['nodeMode'],
  sidechains: ['sidechains'],
  sync: ['sync'],
  binaries: ['binaries'],
  chains: ['chain'],
  chain: (name: string) => ['chain', name],
  slots: ['l1', 'slots'],
  proposals: ['l1', 'proposals'],
  bundles: (slot: number) => ['l1', 'bundles', slot],
  votes: ['l1', 'votes'],
  m4History: ['l1', 'm4History'],
  bundleVotes: (slot: number) => ['l1', 'bundleVotes', slot],
  slotDeposits: (walletId: string, slot: number) => ['l1', 'slotDeposits', walletId, slot],
};

export function useNetwork() {
  const orchestrator = useClient(OrchestratorService);
  const query = useQuery({
    queryKey: keys.network,
    queryFn: () => orchestrator.getDatadirNetwork({}),
    staleTime: Infinity,
  });
  const id = query.data?.selectedId ?? '';
  return { ...query, id, name: query.data?.selectedName ?? '', ticker: tickerForNetwork(id) };
}

// A preview of a send with frozen coins locks them in Core, and that lock counts as a wallet write.
const previewKeys = new Set(['previewSend', 'bump']);

/** Holds the L1 balance from WatchBalance and refreshes the reads when the wallet or its history changes. */
export function useBalanceStream() {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const last = useRef<string | null>(null);
  const lastWallet = useRef<string | null>(null);
  const lastHolds = useRef<bigint | null>(null);
  return useStream(
    (signal) => wallet.watchBalance({}, { signal }),
    (frame) => {
      if (frame.heartbeat) {
        return;
      }
      if (frame.error) {
        queryClient.setQueryData(keys.balance, { error: frame.error });
        lastWallet.current = '';
        void queryClient.invalidateQueries({ queryKey: keys.walletStatus });
        return;
      }
      if (frame.balance) {
        queryClient.setQueryData(keys.balance, { balance: frame.balance });
      }
      const mark = `${frame.walletId}|${frame.newestTxid}|${frame.walletWrites}`;
      if (last.current !== null && last.current !== mark) {
        const writesOnly = last.current.slice(0, last.current.lastIndexOf('|')) === mark.slice(0, mark.lastIndexOf('|'));
        void queryClient.invalidateQueries({
          queryKey: keys.l1,
          predicate: (q) => q.queryKey[1] !== 'balance' && !(writesOnly && previewKeys.has(q.queryKey[1] as string)),
        });
      }
      if (lastWallet.current !== null && lastWallet.current !== frame.walletId) {
        void queryClient.invalidateQueries({ queryKey: keys.wallets });
        void queryClient.invalidateQueries({ queryKey: keys.walletStatus });
        void queryClient.invalidateQueries({ queryKey: keys.chains });
      }
      if (lastHolds.current !== null && lastHolds.current !== frame.holdWrites) {
        void queryClient.invalidateQueries({ queryKey: keys.frozen });
      }
      last.current = mark;
      lastWallet.current = frame.walletId;
      lastHolds.current = frame.holdWrites;
    },
  );
}

export type BalanceState = { balance?: GetBalanceResponse; error?: string };

export function useBalance() {
  return useQuery<BalanceState>({ queryKey: keys.balance, enabled: false });
}

export function useBinariesStream() {
  const orchestrator = useClient(OrchestratorService);
  const queryClient = useQueryClient();
  const [binaries, setBinaries] = useState<BinaryStatusMsg[] | null>(null);
  const error = useStream(
    (signal) => orchestrator.watchBinaries({}, { signal }),
    (frame) => {
      if (!frame.heartbeat) {
        setBinaries(frame.binaries);
        queryClient.setQueryData(keys.binaries, frame.binaries);
      }
    },
  );
  return { binaries, error };
}

/** The binary downloads that run, by binary type, while the component lives. */
export function useDownloadsStream(): Map<number, DownloadProgress> {
  const orchestrator = useClient(OrchestratorService);
  const [downloads, setDownloads] = useState(() => new Map<number, DownloadProgress>());
  useStream(
    (signal) => orchestrator.watchDownloadStatus({}, { signal }),
    (frame) => {
      if (!frame.heartbeat) {
        setDownloads(
          new Map(frame.downloads.map((d) => [d.binary, { mbDownloaded: Number(d.mbDownloaded), mbTotal: Number(d.mbTotal) }])),
        );
      }
    },
  );
  return downloads;
}

/** The binaries of the last frame of the stream that the shell holds. */
export function useBinaries() {
  return useQuery<BinaryStatusMsg[]>({ queryKey: keys.binaries, enabled: false });
}

/** Holds the sync status and refreshes the network, L1 and sidechain reads on a new block. */
export function useSyncStream() {
  const orchestrator = useClient(OrchestratorService);
  const queryClient = useQueryClient();
  const lastL1 = useRef<number | null>(null);
  const lastChains = useRef(new Map<string, number>());
  return useStream(
    (signal) => orchestrator.watchSyncStatus({}, { signal }),
    (frame) => {
      if (frame.heartbeat || !frame.status) {
        return;
      }
      const status = frame.status;
      queryClient.setQueryData<GetSyncStatusResponse>(keys.sync, (last) => holdSynced(last, status));
      const l1 = frame.status.mainchain?.blocks ?? null;
      if (lastL1.current !== null && l1 !== lastL1.current) {
        void queryClient.invalidateQueries({ queryKey: keys.l1, predicate: (q) => q.queryKey[1] !== 'balance' });
        void queryClient.invalidateQueries({ queryKey: keys.network });
      }
      lastL1.current = l1;
      for (const chain of frame.status.sidechains) {
        const name = sidechainName(chain.type);
        const blocks = chain.sync?.blocks ?? 0;
        const last = lastChains.current.get(name);
        if (last !== undefined && last !== blocks) {
          void queryClient.invalidateQueries({ queryKey: keys.chain(name) });
        }
        lastChains.current.set(name, blocks);
      }
    },
  );
}

export function useSync() {
  return useQuery<GetSyncStatusResponse>({ queryKey: keys.sync, enabled: false });
}

// A count of 0 gives 100 rows; the history shows every row.
const allTransactionRows = 0x7fffffff;

export function useL1Transactions() {
  const wallet = useClient(WalletManagerService);
  return useQuery({
    queryKey: keys.txs,
    queryFn: async () => groupTransactions((await wallet.listTransactions({ count: allTransactionRows })).transactions),
  });
}

export function useUtxos() {
  const wallet = useClient(WalletManagerService);
  return useQuery({ queryKey: keys.utxos, queryFn: async () => (await wallet.listUnspent({})).utxos });
}

/** The coins the user froze, and the inputs of the saved transactions. */
export function useFrozenCoins() {
  const wallet = useClient(WalletManagerService);
  return useQuery({ queryKey: keys.frozen, queryFn: () => wallet.listFrozenCoins({}) });
}

export function useWallets() {
  const wallet = useClient(WalletManagerService);
  return useQuery({ queryKey: keys.wallets, queryFn: () => wallet.listWallets({}) });
}

/** The lock state of the wallet file. */
export function useWalletStatus() {
  const wallet = useClient(WalletManagerService);
  return useQuery({ queryKey: keys.walletStatus, queryFn: () => wallet.getWalletStatus({}) });
}

export function useNodeMode() {
  const wallet = useClient(WalletManagerService);
  return useQuery({ queryKey: keys.nodeMode, queryFn: () => wallet.getNodeMode({}), staleTime: Infinity });
}

/** Sidechain titles by slot, from the enforcer. */
/** The active sidechains by slot. */
export function useSlots() {
  const drivechain = useBitwindowdClient(DrivechainService);
  return useQuery({
    queryKey: keys.slots,
    queryFn: async () => {
      const out = new Map<number, ListSidechainsResponse_Sidechain>();
      for (const s of (await drivechain.listSidechains({})).sidechains) {
        out.set(s.slot, s);
      }
      return out;
    },
  });
}

export function useSidechains() {
  const validator = useClient(ValidatorService);
  const drivechain = useBitwindowdClient(DrivechainService);
  const query = useQuery({
    queryKey: keys.sidechains,
    queryFn: async () => {
      if (publicMode) {
        const { sidechains } = await drivechain.listSidechains({});
        return new Map(sidechains.map((s) => [s.slot, s.title || `Sidechain ${s.slot}`]));
      }
      const res = await validator.getSidechains({});
      const titles = new Map<number, string>();
      for (const s of res.sidechains) {
        const slot = s.sidechainNumber;
        const title = s.declaration?.sidechainDeclaration.case === 'v0' ? s.declaration.sidechainDeclaration.value.title : '';
        if (slot !== undefined) {
          titles.set(slot, title || `Sidechain ${slot}`);
        }
      }
      return titles;
    },
    staleTime: 60_000,
  });
  const chainName = (slot: number) => query.data?.get(slot) ?? `Sidechain ${slot}`;
  return { ...query, chainName };
}

/** The fee rate for a confirmation target. A backend with no estimate gives the 1 sat/vB minimum. */
export function useFeeRate(target: number) {
  const wallet = useClient(WalletManagerService);
  const query = useQuery({
    queryKey: [...keys.l1, 'feeRate', target],
    queryFn: () => wallet.estimateFee({ confTarget: target }),
    staleTime: 30_000,
  });
  const rate = query.data?.satPerVbyte ?? 0;
  return { ...query, rate: rate > 0 ? rate : 1, estimated: rate > 0 };
}
