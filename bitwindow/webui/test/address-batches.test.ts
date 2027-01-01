import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createClient, createRouterTransport, type HandlerContext } from '@connectrpc/connect';
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  type Address,
  AddressSchema,
  Chain,
  ChainService,
  type GetWalletStateRequest,
  type ListTransactionsRequest,
  type WalletState,
  WalletStateSchema,
  type WalletTransaction,
  WalletTransactionSchema,
} from '@/gen/web/v1/chain_pb';
import { type WatchEvent, WatchEventSchema, type WatchRequest, WatchService } from '@/gen/web/v1/watch_pb';
import { addressBatches, batchPollMs, maxBatchAddresses, maxLiveBatches } from '@/lib/wallet/address-batches';
import { toHex } from '@/lib/wallet/bytes';

const addr = (i: number, chain = Chain.L1) =>
  create(AddressSchema, { chain, value: new Uint8Array([chain, i >> 16, (i >> 8) & 0xff, i & 0xff]) });
const addrs = (n: number, chain = Chain.L1) => Array.from({ length: n }, (_, i) => addr(i, chain));
const key = (a: Address) => toHex(a.value);
const id = (i: number) => new Uint8Array(32).fill(i);

interface LedgerTx {
  n: number;
  chain: Chain;
  height?: number;
  fee: bigint;
  ins: { tx: number; vout: number }[];
  outs: { to: Address; sats: bigint }[];
}

interface Stream {
  addresses: Address[];
  push: (event: WatchEvent) => void;
  end: (err?: Error) => void;
}

/** A ledger behind the real RPC clients. It refuses what the web API refuses, and computes each reply from its transactions. */
class Ledger {
  txs: LedgerTx[] = [];
  tip = 100;
  pageSize = 500;
  stateCalls: Address[][] = [];
  listCalls: { addresses: Address[]; pageToken: string }[] = [];
  streams = new Set<Stream>();
  opened = 0;
  onState: (call: number) => void | Promise<void> = () => {};
  onList: (call: number) => void = () => {};

  readonly api = (() => {
    const transport = createRouterTransport(({ service }) => {
      service(ChainService, {
        getWalletState: async (req: GetWalletStateRequest) => {
          this.check(req.addresses);
          this.stateCalls.push(req.addresses);
          await this.onState(this.stateCalls.length);
          return { state: this.state(req.addresses) };
        },
        listTransactions: (req: ListTransactionsRequest) => {
          this.check(req.addresses);
          this.listCalls.push({ addresses: req.addresses, pageToken: req.pageToken });
          this.onList(this.listCalls.length);
          const rows = this.rows(req.addresses);
          const from = Number(req.pageToken || 0);
          const to = from + Math.min(req.limit, this.pageSize);
          return { transactions: rows.slice(from, to), nextPageToken: to < rows.length ? String(to) : '' };
        },
      });
      service(WatchService, { watch: (req: WatchRequest, ctx: HandlerContext) => this.watch(req.addresses, ctx.signal) });
    });
    return addressBatches(createClient(ChainService, transport), createClient(WatchService, transport));
  })();

  /** Tells each stream that holds an address of `tx` about it. */
  announce(tx: LedgerTx, removed = false) {
    for (const s of this.streams) {
      const transaction = this.row(tx, s.addresses);
      if (transaction) {
        const chainState = this.state(s.addresses).chains.find((c) => c.chain === tx.chain);
        s.push(create(WatchEventSchema, { event: { case: 'tx', value: { transaction, removed, chainState } } }));
      }
    }
  }

  mine() {
    this.tip++;
    for (const s of this.streams) {
      s.push(create(WatchEventSchema, { event: { case: 'tip', value: { chain: Chain.L1, tip: this.tipOf() } } }));
    }
  }

  private check(addresses: Address[]) {
    if (addresses.length === 0 || addresses.length > 1000) {
      throw new ConnectError(`${addresses.length} addresses`, Code.InvalidArgument);
    }
  }

  private tipOf() {
    return { height: this.tip, hash: id(this.tip) };
  }

  private state(addresses: Address[]): WalletState {
    const own = new Set(addresses.map(key));
    return create(WalletStateSchema, {
      chains: [...new Set(addresses.map((a) => a.chain))].map((chain) => {
        const txs = this.txs.filter((t) => t.chain === chain);
        const spentBy = new Map(txs.flatMap((t) => t.ins.map((i) => [`${i.tx}:${i.vout}`, t] as const)));
        const outs = txs.flatMap((t) => t.outs.map((o, vout) => ({ t, o, vout, by: spentBy.get(`${t.n}:${vout}`) })));
        const mine = outs.filter(({ o }) => own.has(key(o.to)));
        const unspent = mine.filter(({ by }) => by?.height === undefined);
        const total = (list: typeof mine) => list.reduce((n, { o }) => n + o.sats, 0n);
        return {
          chain,
          confirmedSats: total(unspent.filter(({ t }) => t.height !== undefined)),
          pendingSats: total(unspent.filter(({ t }) => t.height === undefined)) - total(unspent.filter(({ by }) => by)),
          utxos: unspent.map(({ t, o, vout, by }) => ({
            address: o.to,
            txid: id(t.n),
            vout,
            valueSats: o.sats,
            height: t.height,
            spentTxid: by ? id(by.n) : undefined,
          })),
          usedAddresses: [...new Map(mine.map(({ o }) => [key(o.to), o.to])).values()],
          tip: this.tipOf(),
        };
      }),
    });
  }

  private row(tx: LedgerTx, addresses: Address[]): WalletTransaction | undefined {
    const own = new Set(addresses.map(key));
    const received = tx.outs.filter((o) => own.has(key(o.to)));
    const sent = tx.ins
      .map((i) => this.txs.find((t) => t.n === i.tx)?.outs[i.vout])
      .filter((o) => o !== undefined && own.has(key(o.to)));
    if (received.length + sent.length === 0) {
      return undefined;
    }
    const netSats = received.reduce((n, o) => n + o.sats, 0n) - sent.reduce((n, o) => n + (o?.sats ?? 0n), 0n);
    return create(WalletTransactionSchema, { chain: tx.chain, txid: id(tx.n), height: tx.height, netSats, feeSats: tx.fee });
  }

  private rows(addresses: Address[]): WalletTransaction[] {
    return this.txs
      .flatMap((t) => this.row(t, addresses) ?? [])
      .sort((a, b) => (b.height ?? Number.MAX_SAFE_INTEGER) - (a.height ?? Number.MAX_SAFE_INTEGER));
  }

  private async *watch(addresses: Address[], signal: AbortSignal): AsyncGenerator<WatchEvent> {
    this.check(addresses);
    this.opened++;
    const queue: WatchEvent[] = [create(WatchEventSchema, { event: { case: 'state', value: this.state(addresses) } })];
    let ended: { err?: Error } | undefined;
    let wake = () => {};
    const stream: Stream = {
      addresses,
      push: (event) => {
        queue.push(event);
        wake();
      },
      end: (err) => {
        ended = { err };
        wake();
      },
    };
    const aborted = () => stream.end();
    signal.addEventListener('abort', aborted);
    this.streams.add(stream);
    try {
      for (;;) {
        const event = queue.shift();
        if (event) {
          yield event;
        } else if (ended) {
          if (ended.err) {
            throw ended.err;
          }
          return;
        } else {
          await new Promise<void>((resolve) => {
            wake = resolve;
          });
        }
      }
    } finally {
      signal.removeEventListener('abort', aborted);
      this.streams.delete(stream);
    }
  }
}

const receive = (n: number, to: Address, sats: bigint, height?: number): LedgerTx => ({
  n,
  chain: to.chain,
  height,
  fee: 7n,
  ins: [],
  outs: [{ to, sats }],
});

/** A ledger where transaction 2 spends a coin of the first batch, with change in the third batch. */
function spanning(height?: number): Ledger {
  const ledger = new Ledger();
  ledger.txs = [
    receive(1, addr(5), 10_000n, 90),
    { n: 2, chain: Chain.L1, height, fee: 300n, ins: [{ tx: 1, vout: 0 }], outs: [{ to: addr(2100), sats: 6_700n }] },
  ];
  return ledger;
}

const l1 = (state: WalletState | undefined) => state?.chains.find((c) => c.chain === Chain.L1);
const stateOf = (r: IteratorResult<WatchEvent>): WalletState => {
  const event = (r.value as WatchEvent | undefined)?.event;
  if (event?.case !== 'state') {
    throw new Error(`the event is ${event?.case}`);
  }
  return event.value;
};

function open(ledger: Ledger, addresses: Address[]) {
  const controller = new AbortController();
  const events = ledger.api.watch(addresses, controller.signal)[Symbol.asyncIterator]();
  return { controller, events };
}

const noStreams = (ledger: Ledger) => vi.waitFor(() => expect(ledger.streams.size).toBe(0));

afterEach(() => {
  vi.useRealTimers();
});

describe('getWalletState', () => {
  it('sends one request for 1000 addresses', async () => {
    const ledger = spanning();
    await ledger.api.getWalletState(addrs(maxBatchAddresses));
    expect(ledger.stateCalls.map((a) => a.length)).toEqual([1000]);
  });

  it('merges the batches of each chain', async () => {
    const ledger = spanning();
    ledger.txs.push(receive(3, addr(1400, Chain.THUNDER), 55n, 91));
    const state = await ledger.api.getWalletState([...addrs(2500), ...addrs(1500, Chain.THUNDER)]);
    expect(ledger.stateCalls.map((a) => a.length)).toEqual([1000, 1000, 1000, 1000]);
    expect(state?.chains.map((c) => c.chain)).toEqual([Chain.L1, Chain.THUNDER]);
    expect(l1(state)).toMatchObject({ confirmedSats: 10_000n, pendingSats: -3_300n, tip: { height: 100 } });
    expect(l1(state)?.utxos.map((u) => [u.txid[0], u.spentTxid[0]])).toEqual([
      [1, 2],
      [2, undefined],
    ]);
    expect(l1(state)?.usedAddresses.map(key)).toEqual([addr(5), addr(2100)].map(key));
    expect(state?.chains[1]).toMatchObject({ confirmedSats: 55n, pendingSats: 0n });
  });

  it('counts an address that the list repeats one time', async () => {
    const ledger = spanning(95);
    const state = await ledger.api.getWalletState([...addrs(2500), ...addrs(2500)]);
    expect(ledger.stateCalls).toHaveLength(3);
    expect(l1(state)?.confirmedSats).toBe(6_700n);
    expect(l1(state)?.utxos).toHaveLength(1);
  });

  it('reads all batches again when a block lands between them', async () => {
    const ledger = spanning();
    ledger.onState = async (call) => {
      if (call === 2) {
        await new Promise((resolve) => setTimeout(resolve, 20));
        ledger.tip = 101;
        ledger.txs[1].height = 101;
      }
    };
    const state = await ledger.api.getWalletState(addrs(2500));
    expect(ledger.stateCalls).toHaveLength(6);
    expect(l1(state)).toMatchObject({ confirmedSats: 6_700n, pendingSats: 0n, tip: { height: 101 } });
  });

  it('fails when the tip never agrees', async () => {
    const ledger = spanning();
    ledger.onState = async (call) => {
      await new Promise((resolve) => setTimeout(resolve, call * 10));
      ledger.tip++;
    };
    await expect(ledger.api.getWalletState(addrs(2500))).rejects.toMatchObject({ code: Code.Unavailable });
  });

  it('fails when one batch fails, and sends no more requests', async () => {
    const ledger = new Ledger();
    ledger.onState = (call) => {
      if (call === 2) {
        throw new ConnectError('node down', Code.Internal);
      }
    };
    await expect(ledger.api.getWalletState(addrs(20_000))).rejects.toMatchObject({ code: Code.Internal });
    await new Promise((resolve) => setTimeout(resolve, 50));
    expect(ledger.stateCalls.length).toBeLessThan(10);
  });
});

describe('transactions', () => {
  it('reads each page of one batch', async () => {
    const ledger = new Ledger();
    ledger.pageSize = 2;
    ledger.txs = [1, 2, 3, 4, 5].map((n) => receive(n, addr(n), 10n, 90 + n));
    const txs = await ledger.api.transactions(addrs(10));
    expect(txs.map((t) => t.txid[0])).toEqual([5, 4, 3, 2, 1]);
    expect(ledger.listCalls.map((c) => c.pageToken)).toEqual(['', '2', '4']);
  });

  it('nets a transaction that spans batches, with its fee one time', async () => {
    const txs = await spanning(95).api.transactions(addrs(2500));
    expect(txs.map((t) => [t.txid[0], t.netSats, t.feeSats])).toEqual([
      [2, -3_300n, 300n],
      [1, 10_000n, 7n],
    ]);
  });

  it('reads each page of each batch and puts the newest first', async () => {
    const ledger = spanning();
    ledger.pageSize = 1;
    ledger.txs.push(receive(3, addr(1500), 1n, 92), receive(4, addr(1501), 1n, 88), receive(5, addr(2200), 1n, 91));
    const txs = await ledger.api.transactions(addrs(2500));
    expect(txs.map((t) => t.txid[0])).toEqual([2, 3, 5, 1, 4]);
    expect(txs[0].netSats).toBe(-3_300n);
  });

  it('counts a row one time when a new transaction moves it to the next page', async () => {
    const ledger = spanning(95);
    ledger.pageSize = 1;
    ledger.onList = (call) => {
      if (call === 4) {
        ledger.txs.push(receive(9, addr(6), 1n));
      }
    };
    const txs = await ledger.api.transactions(addrs(2500));
    const ids = txs.map((t) => t.txid[0]);
    expect(new Set(ids).size).toBe(ids.length);
    expect(txs.find((t) => t.txid[0] === 2)?.netSats).toBe(-3_300n);
    expect(txs.find((t) => t.txid[0] === 1)?.netSats).toBe(10_000n);
  });

  it('fails when one batch fails', async () => {
    const ledger = spanning();
    ledger.onList = (call) => {
      if (call === 3) {
        throw new ConnectError('node down', Code.Unavailable);
      }
    };
    await expect(ledger.api.transactions(addrs(2500))).rejects.toMatchObject({ code: Code.Unavailable });
  });
});

describe('watch', () => {
  it('passes the events of one stream through for 1000 addresses', async () => {
    const ledger = new Ledger();
    const { controller, events } = open(ledger, addrs(1000));
    expect(l1(stateOf(await events.next()))?.confirmedSats).toBe(0n);
    ledger.mine();
    expect((await events.next()).value.event).toMatchObject({ case: 'tip', value: { tip: { height: 101 } } });
    expect(ledger.stateCalls).toHaveLength(0);
    const next = events.next();
    controller.abort();
    await expect(next).rejects.toMatchObject({ code: Code.Canceled });
    await noStreams(ledger);
  });

  it('gives one full state for a transaction that spans batches, and for its block', async () => {
    const ledger = spanning();
    const spend = ledger.txs.pop() as LedgerTx;
    const { controller, events } = open(ledger, addrs(2500));
    expect(l1(stateOf(await events.next()))).toMatchObject({ confirmedSats: 10_000n, pendingSats: 0n });
    expect(ledger.streams.size).toBe(3);

    ledger.txs.push(spend);
    ledger.announce(spend);
    expect(l1(stateOf(await events.next()))).toMatchObject({ confirmedSats: 10_000n, pendingSats: -3_300n });

    spend.height = 101;
    ledger.mine();
    ledger.announce(spend);
    expect(l1(stateOf(await events.next()))).toMatchObject({ confirmedSats: 6_700n, pendingSats: 0n, tip: { height: 101 } });
    controller.abort();
    await noStreams(ledger);
  });

  it('gives a new tip', async () => {
    const ledger = new Ledger();
    const { controller, events } = open(ledger, addrs(1001));
    await events.next();
    ledger.mine();
    expect(l1(stateOf(await events.next()))?.tip?.height).toBe(101);
    controller.abort();
  });

  it('gives a transaction that left the mempool one time, with its full net', async () => {
    const ledger = spanning();
    const { controller, events } = open(ledger, addrs(2500));
    await events.next();
    const spend = ledger.txs[1];
    ledger.announce(spend, true);
    ledger.txs.pop();
    const { event } = (await events.next()).value;
    expect(event).toMatchObject({
      case: 'tx',
      value: { removed: true, transaction: { netSats: -3_300n, feeSats: 300n }, chainState: { confirmedSats: 10_000n, pendingSats: 0n } },
    });
    expect(l1(stateOf(await events.next()))).toMatchObject({ confirmedSats: 10_000n, pendingSats: 0n });
    controller.abort();
  });

  it('reads again when a transaction lands during the read', async () => {
    const ledger = spanning();
    const spend = ledger.txs.pop() as LedgerTx;
    ledger.onState = async (call) => {
      if (call === 3) {
        await new Promise((resolve) => setTimeout(resolve, 20));
        ledger.txs.push(spend);
        ledger.announce(spend);
        await new Promise((resolve) => setTimeout(resolve, 20));
      }
    };
    const { controller, events } = open(ledger, addrs(2500));
    expect(l1(stateOf(await events.next()))).toMatchObject({ confirmedSats: 10_000n, pendingSats: -3_300n });
    controller.abort();
  });

  it('limits the streams, and finds a payment to a batch with no stream', async () => {
    vi.useFakeTimers({ toFake: ['setInterval', 'clearInterval'] });
    const ledger = new Ledger();
    const { controller, events } = open(ledger, addrs(6500));
    await events.next();
    expect(ledger.opened).toBe(maxLiveBatches);
    const reads = ledger.stateCalls.length;

    const next = events.next();
    vi.advanceTimersByTime(batchPollMs);
    await vi.waitFor(() => expect(ledger.stateCalls.length).toBe(reads + 7));
    const pay = receive(1, addr(6400), 500n);
    ledger.txs.push(pay);
    ledger.announce(pay);
    vi.advanceTimersByTime(batchPollMs);
    expect(l1(stateOf(await next))?.pendingSats).toBe(500n);

    controller.abort();
    await expect(events.next()).rejects.toMatchObject({ code: Code.Canceled });
    expect(vi.getTimerCount()).toBe(0);
    await noStreams(ledger);
  });

  it('stops each stream on an abort', async () => {
    const ledger = new Ledger();
    const { controller, events } = open(ledger, addrs(2500));
    await events.next();
    const next = events.next();
    controller.abort();
    await expect(next).rejects.toMatchObject({ code: Code.Canceled });
    await noStreams(ledger);
  });

  it('opens no stream for an aborted signal', async () => {
    const ledger = new Ledger();
    const { controller, events } = open(ledger, addrs(2500));
    controller.abort();
    await expect(events.next()).rejects.toMatchObject({ code: Code.Canceled });
    expect(ledger.opened).toBe(0);
  });

  it('stops each stream when the reader stops', async () => {
    const ledger = new Ledger();
    for await (const event of ledger.api.watch(addrs(2500), new AbortController().signal)) {
      expect(event.event.case).toBe('state');
      break;
    }
    await noStreams(ledger);
  });

  it('fails and stops the other streams when one stream fails', async () => {
    const ledger = new Ledger();
    const { events } = open(ledger, addrs(2500));
    await events.next();
    [...ledger.streams][1].end(new ConnectError('node down', Code.Unavailable));
    await expect(events.next()).rejects.toMatchObject({ code: Code.Unavailable, rawMessage: 'node down' });
    await noStreams(ledger);
  });

  it('ends and stops the other streams when one stream ends', async () => {
    const ledger = new Ledger();
    const { events } = open(ledger, addrs(2500));
    await events.next();
    [...ledger.streams][2].end();
    expect((await events.next()).done).toBe(true);
    await noStreams(ledger);
  });

  it('fails and stops each stream when a state read fails', async () => {
    const ledger = new Ledger();
    ledger.onState = () => {
      throw new ConnectError('node down', Code.Internal);
    };
    const { events } = open(ledger, addrs(2500));
    await expect(events.next()).rejects.toMatchObject({ code: Code.Internal });
    await noStreams(ledger);
  });
});
