import { create, equals } from '@bufbuild/protobuf';
import { type Client, Code, ConnectError } from '@connectrpc/connect';
import {
  type Address,
  type Chain,
  type ChainService,
  type ChainState,
  ChainStateSchema,
  type WalletState,
  WalletStateSchema,
  type WalletTransaction,
} from '@/gen/web/v1/chain_pb';
import { type WatchEvent, WatchEventSchema, type WatchService } from '@/gen/web/v1/watch_pb';
import { toHex } from '@/lib/wallet/bytes';

/** The most addresses the web API accepts in one request. */
export const maxBatchAddresses = 1000;

/** The most Watch streams at one time. An HTTP/1.1 browser opens only six connections to one host. */
export const maxLiveBatches = 4;

/** The time between two reads of the batches that have no Watch stream. */
export const batchPollMs = 30_000;

const historyPageSize = 500;
const maxParallelReads = 4;
const maxStateReads = 3;

/** One change gives an event on each stream. This wait puts them in one read. */
const settleMs = 100;

export interface AddressBatches {
  /** The state of all `addresses`. */
  getWalletState(addresses: Address[]): Promise<WalletState | undefined>;
  /**
   * The full state first, then each change. Above `maxBatchAddresses`, a change is a full state, or a removed
   * transaction. The first `maxLiveBatches` batches are live, and the others update each `batchPollMs`.
   */
  watch(addresses: Address[], signal: AbortSignal): AsyncIterable<WatchEvent>;
  /** The full history of `addresses`, with one row for each transaction. Each chain is newest first. */
  transactions(addresses: Address[]): Promise<WalletTransaction[]>;
}

/** Reads any number of addresses through requests that the web API accepts. */
export function addressBatches(chain: Client<typeof ChainService>, watcher: Client<typeof WatchService>): AddressBatches {
  const readState = async (batches: Address[][], signal?: AbortSignal): Promise<WalletState> => {
    for (let read = 0; read < maxStateReads; read++) {
      const states = await mapBatches(batches, async (addresses) => (await chain.getWalletState({ addresses }, { signal })).state);
      const chains = states.flatMap((s) => s?.chains ?? []);
      if (sameTips(chains)) {
        return mergeChains(chains);
      }
    }
    throw new ConnectError('the chain tip changed during the wallet scan', Code.Unavailable);
  };

  const readHistory = async (addresses: Address[]): Promise<Map<string, WalletTransaction>> => {
    const rows = new Map<string, WalletTransaction>();
    let pageToken = '';
    do {
      const res = await chain.listTransactions({ addresses, pageToken, limit: historyPageSize });
      for (const tx of res.transactions) {
        rows.set(txKey(tx), tx);
      }
      pageToken = res.nextPageToken;
    } while (pageToken !== '');
    return rows;
  };

  async function* watchBatches(batches: Address[][], signal: AbortSignal): AsyncGenerator<WatchEvent> {
    const live = batches.slice(0, maxLiveBatches);
    const controller = new AbortController();
    const removed = new Map<string, WalletTransaction>();
    let opened = 0;
    let stale = false;
    let stop: { error?: unknown } | undefined;
    let wake = () => {};

    const finish = (result: { error?: unknown }) => {
      stop ??= result;
      wake();
    };
    const refresh = () => {
      stale = true;
      wake();
    };
    const onAbort = () => {
      finish({ error: new ConnectError('the watch stopped', Code.Canceled) });
      controller.abort();
    };
    const follow = async (addresses: Address[]) => {
      try {
        let first = true;
        for await (const { event } of watcher.watch({ addresses }, { signal: controller.signal })) {
          if (event.case === 'tx' && event.value.transaction) {
            const tx = event.value.transaction;
            const key = txKey(tx);
            if (event.value.removed) {
              removed.set(key, combine(removed.get(key), tx));
            } else {
              removed.delete(key);
            }
          }
          if (first) {
            first = false;
            opened++;
          }
          if (opened === live.length) {
            refresh();
          }
        }
        finish({});
      } catch (error) {
        finish({ error });
      }
    };

    signal.addEventListener('abort', onAbort, { once: true });
    if (signal.aborted) {
      onAbort();
    }
    const poll = batches.length > live.length ? setInterval(refresh, batchPollMs) : undefined;
    try {
      if (stop === undefined) {
        for (const addresses of live) {
          void follow(addresses);
        }
      }
      let last: WalletState | undefined;
      let reads = 0;
      for (;;) {
        if (stop !== undefined) {
          if ('error' in stop) {
            throw stop.error;
          }
          return;
        }
        if (!stale || opened < live.length) {
          await new Promise<void>((resolve) => {
            wake = resolve;
          });
          continue;
        }
        await new Promise((resolve) => setTimeout(resolve, settleMs));
        if (stop !== undefined) {
          continue;
        }
        stale = false;
        const state = await readState(batches, controller.signal);
        // A change during the read can show in only some of the batches.
        if (stop !== undefined || (stale && ++reads < maxStateReads)) {
          continue;
        }
        reads = 0;
        const gone = [...removed.values()];
        removed.clear();
        for (const transaction of gone) {
          const chainState = state.chains.find((c) => c.chain === transaction.chain);
          yield create(WatchEventSchema, { event: { case: 'tx', value: { transaction, removed: true, chainState } } });
        }
        if (last === undefined || !equals(WalletStateSchema, last, state)) {
          last = state;
          yield create(WatchEventSchema, { event: { case: 'state', value: state } });
        }
      }
    } finally {
      clearInterval(poll);
      signal.removeEventListener('abort', onAbort);
      controller.abort();
    }
  }

  return {
    async getWalletState(addresses) {
      const batches = split(addresses);
      return batches.length > 1 ? readState(batches) : (await chain.getWalletState({ addresses: batches[0] })).state;
    },

    watch(addresses, signal) {
      const batches = split(addresses);
      return batches.length > 1 ? watchBatches(batches, signal) : watcher.watch({ addresses: batches[0] }, { signal });
    },

    async transactions(addresses) {
      const batches = split(addresses);
      const histories = await mapBatches(batches, readHistory);
      if (histories.length === 1) {
        return histories.flatMap((rows) => [...rows.values()]);
      }
      const merged = new Map<string, WalletTransaction>();
      for (const [key, tx] of histories.flatMap((rows) => [...rows])) {
        merged.set(key, combine(merged.get(key), tx));
      }
      return [...merged.values()].sort(newestFirst);
    },
  };
}

/** Each address is in one batch only, so the sums of the batches count each coin one time. */
function split(addresses: Address[]): Address[][] {
  if (addresses.length <= maxBatchAddresses) {
    return [addresses];
  }
  const unique = [...new Map(addresses.map((a) => [`${a.chain}:${toHex(a.value)}`, a])).values()];
  return Array.from({ length: Math.ceil(unique.length / maxBatchAddresses) }, (_, i) =>
    unique.slice(i * maxBatchAddresses, (i + 1) * maxBatchAddresses),
  );
}

async function mapBatches<T>(batches: Address[][], read: (addresses: Address[]) => Promise<T>): Promise<T[]> {
  const out: T[] = [];
  const queue = [...batches.entries()];
  const worker = async () => {
    for (let job = queue.shift(); job !== undefined; job = queue.shift()) {
      const [i, addresses] = job;
      try {
        out[i] = await read(addresses);
      } catch (err) {
        queue.length = 0;
        throw err;
      }
    }
  };
  await Promise.all(Array.from({ length: maxParallelReads }, worker));
  return out;
}

function sameTips(states: ChainState[]): boolean {
  const tips = new Map<Chain, string>();
  return states.every(({ chain, tip }) => {
    if (tip === undefined) {
      return true;
    }
    const hash = toHex(tip.hash);
    const known = tips.get(chain) ?? hash;
    tips.set(chain, known);
    return known === hash;
  });
}

function mergeChains(states: ChainState[]): WalletState {
  const chains = new Map<Chain, ChainState>();
  for (const s of states) {
    const merged = chains.get(s.chain) ?? create(ChainStateSchema, { chain: s.chain });
    merged.confirmedSats += s.confirmedSats;
    merged.pendingSats += s.pendingSats;
    merged.utxos = merged.utxos.concat(s.utxos);
    merged.usedAddresses = merged.usedAddresses.concat(s.usedAddresses);
    merged.tip ??= s.tip;
    chains.set(s.chain, merged);
  }
  return create(WalletStateSchema, { chains: [...chains.values()] });
}

function txKey(tx: WalletTransaction): string {
  return `${tx.chain}:${toHex(tx.txid)}`;
}

/** Joins the rows that two batches have for one transaction. The net is per batch, and the fee is for the full transaction. */
function combine(a: WalletTransaction | undefined, b: WalletTransaction): WalletTransaction {
  if (a === undefined) {
    return b;
  }
  const latest = a.height === undefined ? b : a;
  return { ...latest, netSats: a.netSats + b.netSats, feeSats: a.feeSats > b.feeSats ? a.feeSats : b.feeSats };
}

/** Newest first on each chain, with the mempool on top. */
function newestFirst(a: WalletTransaction, b: WalletTransaction): number {
  const height = (tx: WalletTransaction) => tx.height ?? Number.MAX_SAFE_INTEGER;
  const time = (tx: WalletTransaction) => Number(tx.time?.seconds ?? 0n);
  return a.chain - b.chain || height(b) - height(a) || time(b) - time(a);
}
