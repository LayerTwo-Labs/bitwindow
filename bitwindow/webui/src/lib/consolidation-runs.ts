import { create } from '@bufbuild/protobuf';
import { type Run, RunSchema, RunStatus } from '@/gen/consolidation/v1/consolidation_pb';
import type {
  AddressType,
  GetTransactionDetailsResponse,
  TransactionEntry,
  UnspentOutput,
} from '@/gen/walletmanager/v1/walletmanager_pb';
import { addressTypeFor, type ConsolidationBatch, type ConsolidationPlan } from '@/lib/consolidation';

/** Call options that carry the wallet password. */
export type CallOptions = { headers?: Record<string, string> };

/** The calls the runs make. */
export type ConsolidationDeps = {
  listRuns: (walletId: string) => Promise<Run[]>;
  replaceRuns: (walletId: string, runs: Run[], options: CallOptions) => Promise<string[]>;
  saveRun: (run: Run, options: CallOptions) => Promise<void>;
  newAddress: (walletId: string, type: AddressType) => Promise<string>;
  send: (
    input: { walletId: string; address: string; amountSats: bigint; feeRate: number; inputs: UnspentOutput[] },
    options: CallOptions,
  ) => Promise<string>;
  details: (walletId: string, txid: string) => Promise<GetTransactionDetailsResponse>;
  sendAgain: (walletId: string, txid: string, options: CallOptions) => Promise<void>;
  /** Refreshes the coin and freeze reads. */
  coinsChanged: () => Promise<void>;
  /** Refreshes the wallet history. */
  historyChanged: () => Promise<void>;
  errorText: (err: unknown) => string;
};

/** One transaction of a plan, and what happened to it. */
export class ConsolidationRun {
  id = '';
  address: string | null = null;
  txid: string | null = null;
  error: string | null = null;
  coinsFrozen = false;
  /** True when bitwindowd does not hold the newest state of this run. */
  unsaved = false;
  /** True when the next save gives the coins back. */
  releaseOnSave = false;

  constructor(
    readonly index: number,
    readonly outpoints: string[],
    public vbytes: number,
    public outputSats: number,
    public status: RunStatus = RunStatus.QUEUED,
  ) {}

  get coinCount(): number {
    return this.outpoints.length;
  }

  static fromProto(index: number, run: Run): ConsolidationRun {
    const r = new ConsolidationRun(index, [...run.outpoints], Number(run.vbytes), Number(run.outputSats), run.status);
    r.id = run.id;
    r.address = run.address || null;
    r.txid = run.txid || null;
    r.error = run.error || null;
    r.coinsFrozen = run.coinsFrozen;
    return r;
  }

  toProto(coinsFrozen = this.coinsFrozen): Run {
    return create(RunSchema, {
      id: this.id,
      outpoints: this.outpoints,
      status: this.status,
      vbytes: BigInt(this.vbytes),
      outputSats: BigInt(this.outputSats),
      address: this.address ?? '',
      txid: this.txid ?? '',
      error: this.error ?? '',
      coinsFrozen,
    });
  }

  /** A run that will not broadcast again can give its coins back. */
  get canUnfreeze(): boolean {
    return (
      this.coinsFrozen &&
      (this.status === RunStatus.PENDING || this.status === RunStatus.FAILED || this.status === RunStatus.STOPPED)
    );
  }
}

const nodeMayHoldIt =
  'The coins stay frozen, because the node may still hold the transaction. Unfreeze them once you know it does not.';
const frozenOnTheOldChain =
  'The chain changed before this transaction went out. The coins stay frozen on the old chain, so unfreeze them there.';
const spentElsewhere =
  'Another transaction spent a coin of this run and paid nothing to this wallet. BitWindow unfroze the other coins.';
const sendAgainFailed = 'BitWindow could not send the transaction again: ';
const clearFailed = 'BitWindow could not clear the runs: ';
const saveFailed = 'BitWindow could not save this run: ';
const unfreezeFailed = 'BitWindow could not unfreeze the coins: ';

function joinError(first: string | null, second: string): string {
  return first === null ? second : `${first}\n${second}`;
}

/** The error without its lines that start with the prefix, or null when no line stays. */
export function dropLine(error: string | null, prefix: string): string | null {
  if (error === null) {
    return null;
  }
  const kept = error
    .split('\n')
    .filter((line) => !line.startsWith(prefix))
    .join('\n');
  return kept === '' ? null : kept;
}

/** The newest transaction in the chain of replacements that starts at txid, or txid for a circle. */
export function newestReplacement(txid: string, replacements: Map<string, string>): string {
  const seen = new Set([txid]);
  let newest = txid;
  for (let next = replacements.get(newest); next !== undefined; next = replacements.get(newest)) {
    if (seen.has(next)) {
      return txid;
    }
    seen.add(next);
    newest = next;
  }
  return newest;
}

/** The wallet history the runs read: one row per txid. */
export type WalletTx = {
  txid: string;
  confirmed: boolean;
  notInMempool: boolean;
  abandoned: boolean;
  addresses: Set<string>;
};

export function walletTxs(entries: TransactionEntry[]): WalletTx[] {
  const byTxid = new Map<string, WalletTx>();
  for (const e of entries) {
    if (e.confirmations < 0 || e.replacedByTxid) {
      continue;
    }
    let tx = byTxid.get(e.txid);
    if (!tx) {
      tx = { txid: e.txid, confirmed: e.blockHeight > 0, notInMempool: false, abandoned: false, addresses: new Set() };
      byTxid.set(e.txid, tx);
    }
    tx.notInMempool ||= e.notInMempool;
    tx.abandoned ||= e.abandoned;
    if (e.address) {
      tx.addresses.add(e.address);
    }
  }
  return [...byTxid.values()];
}

export function replacementsOf(entries: TransactionEntry[]): Map<string, string> {
  const map = new Map<string, string>();
  for (const e of entries) {
    for (const replaced of e.replacedTxids) {
      map.set(replaced, e.txid);
    }
    if (e.replacementTxid) {
      map.set(e.txid, e.replacementTxid);
    }
  }
  return map;
}

/** Runs a consolidation plan one transaction at a time, and tracks each one. */
export class ConsolidationRuns {
  runs: ConsolidationRun[] = [];
  running = false;
  loadError: string | null = null;
  private stopRequested = false;
  private chain = '';
  private walletId: string | null = null;
  private walletGeneration = 0;
  private loadedOwner: string | null = null;
  private loadingOwner: string | null = null;
  private dropped = new Set<string>();
  private txs: WalletTx[] = [];
  private replacements = new Map<string, string>();
  private readonly adopting = new Set<ConsolidationRun>();
  private readonly listeners = new Set<() => void>();
  private version = 0;

  constructor(private readonly deps: ConsolidationDeps) {}

  subscribe = (listener: () => void): (() => void) => {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  };

  snapshot = (): number => this.version;

  private notify(): void {
    this.version++;
    for (const listener of this.listeners) {
      listener();
    }
  }

  private get owner(): string {
    return `${this.chain}|${this.walletId}`;
  }

  /** Points the runs at the chain and wallet the backend serves now. */
  setContext(chain: string, walletId: string | null): void {
    if (chain === this.chain && walletId === this.walletId) {
      return;
    }
    if (walletId !== this.walletId) {
      this.walletGeneration++;
    }
    this.chain = chain;
    this.walletId = walletId;
    this.stopRequested = true;
    this.runs = [];
    this.loadedOwner = null;
    this.loadError = null;
    this.running = false;
    this.dropped = new Set();
    this.notify();
    void this.load();
  }

  /** Reads the stored runs of the active wallet one time. */
  async load(): Promise<void> {
    const owner = this.owner;
    const walletId = this.walletId;
    if (walletId === null || this.chain === '' || this.loadedOwner === owner || this.loadingOwner === owner) {
      return;
    }
    this.loadingOwner = owner;
    try {
      const stored = await this.deps.listRuns(walletId);
      if (this.owner !== owner || this.loadedOwner === owner) {
        return;
      }
      this.runs = stored.map((run, i) => ConsolidationRun.fromProto(i, run));
      this.loadedOwner = owner;
      this.loadError = null;
      this.settleInterruptedRuns();
      this.notify();
      this.syncConfirmations();
    } catch (err) {
      if (this.owner === owner && this.loadedOwner !== owner) {
        this.loadError = this.deps.errorText(err);
        this.notify();
      }
    } finally {
      if (this.loadingOwner === owner) {
        this.loadingOwner = null;
      }
    }
  }

  /** Ends the stored runs that no loop drives any more. */
  private settleInterruptedRuns(): void {
    for (const run of this.runs) {
      if (run.status === RunStatus.QUEUED) {
        run.status = RunStatus.STOPPED;
      } else if (run.status === RunStatus.SENDING) {
        run.status = RunStatus.FAILED;
        run.error = joinError(run.error, `BitWindow closed during this send.\n${nodeMayHoldIt}`);
        run.coinsFrozen = true;
      } else {
        continue;
      }
      run.unsaved = true;
    }
  }

  /** Outpoints a queued transaction still waits to spend. */
  get reservedOutpoints(): Set<string> {
    return new Set(
      this.runs
        .filter((r) => r.coinsFrozen && (r.status === RunStatus.QUEUED || r.status === RunStatus.SENDING))
        .flatMap((r) => r.outpoints),
    );
  }

  isDropped(run: ConsolidationRun): boolean {
    return run.status === RunStatus.PENDING && run.txid !== null && this.dropped.has(run.txid);
  }

  get sentCount(): number {
    return this.runs.filter((r) => r.txid !== null).length;
  }

  get confirmedCount(): number {
    return this.runs.filter((r) => r.status === RunStatus.CONFIRMED).length;
  }

  /** True when a run still waits for its transaction, so the history must stay current. */
  get tracksHistory(): boolean {
    return this.runs.some((r) => r.txid !== null || r.address !== null);
  }

  /** Why no new plan can start, or null when one can. */
  get startBlockReason(): string | null {
    if (this.running) {
      return 'A consolidation runs.';
    }
    if (this.loadError !== null) {
      return `BitWindow could not read the last consolidation: ${this.loadError}`;
    }
    if (this.loadedOwner !== this.owner) {
      return 'BitWindow reads the last consolidation.';
    }
    if (this.runs.some((r) => r.status === RunStatus.PENDING || r.coinsFrozen)) {
      return 'The last consolidation still waits. Let it confirm, or unfreeze its coins, before you start another.';
    }
    return null;
  }

  /** Stores each run whose newest state bitwindowd does not hold. */
  private async saveUnsaved(options: CallOptions): Promise<void> {
    for (const run of this.runs.filter((r) => r.unsaved && r.id !== '')) {
      const saved = run.releaseOnSave ? await this.release(run, options) : await this.saveOrShow(run, options);
      if (!saved) {
        return;
      }
    }
  }

  private async release(run: ConsolidationRun, options: CallOptions): Promise<boolean> {
    let saved = true;
    try {
      await this.save(run, options, false);
      run.releaseOnSave = false;
    } catch (err) {
      saved = false;
      run.error = joinError(dropLine(run.error, unfreezeFailed), `${unfreezeFailed}${this.deps.errorText(err)}`);
    }
    this.notify();
    return saved;
  }

  /** Broadcasts every transaction of the plan. Each run freezes its coins before the send. */
  async start(walletId: string, plan: ConsolidationPlan, options: CallOptions): Promise<void> {
    if (plan.isEmpty) {
      throw new Error('the plan holds no transaction');
    }
    const chain = this.chain;
    const walletGeneration = this.walletGeneration;
    await this.saveUnsaved(options);
    if (this.chain !== chain || this.walletGeneration !== walletGeneration) {
      throw new Error('The wallet changed. Start the consolidation again.');
    }
    const unsaved = this.runs.find((r) => r.unsaved && r.id !== '');
    if (unsaved) {
      throw new Error(unsaved.error ?? saveFailed);
    }
    const blocked = this.startBlockReason;
    if (blocked !== null) {
      throw new Error(blocked);
    }

    const active = plan.batches.map((b, i) => new ConsolidationRun(i, b.outpoints, b.vbytes, b.outputSats));
    this.runs = active;
    this.running = true;
    this.stopRequested = false;
    this.notify();

    try {
      const ids = await this.deps.replaceRuns(
        walletId,
        active.map((r) => r.toProto(true)),
        options,
      );
      active.forEach((run, i) => {
        run.id = ids[i];
        run.coinsFrozen = true;
      });
    } catch (err) {
      for (const run of active) {
        run.status = RunStatus.FAILED;
        run.error = this.deps.errorText(err);
      }
      this.finish(active);
      return;
    }

    try {
      await this.deps.coinsChanged();
      for (let i = 0; i < active.length; i++) {
        if (this.chain !== chain || this.walletGeneration !== walletGeneration) {
          return;
        }
        if (this.stopRequested) {
          active[i].status = RunStatus.STOPPED;
          this.notify();
          continue;
        }
        await this.send(walletId, active[i], plan.batches[i], options);
      }
    } finally {
      await this.releaseUnsentRuns(active, chain, options);
      if (this.finish(active) && this.chain === chain && this.walletGeneration === walletGeneration) {
        await this.deps.coinsChanged();
        await this.deps.historyChanged();
      }
    }
  }

  private finish(active: ConsolidationRun[]): boolean {
    if (this.runs !== active) {
      return false;
    }
    this.running = false;
    this.notify();
    return true;
  }

  private async releaseUnsentRuns(runs: ConsolidationRun[], chain: string, options: CallOptions): Promise<void> {
    for (const run of runs) {
      const unsent = run.status === RunStatus.QUEUED || run.status === RunStatus.STOPPED;
      if (!unsent || !run.coinsFrozen) {
        continue;
      }
      if (this.chain !== chain) {
        run.status = RunStatus.FAILED;
        run.error = frozenOnTheOldChain;
        run.unsaved = true;
        continue;
      }
      await this.stop(run, options);
    }
    this.notify();
  }

  /** Stops the consolidation after the transaction that runs now. */
  requestStop(): void {
    this.stopRequested = true;
    this.notify();
  }

  /** Gives the coins of a stuck run back to the wallet. A failed write shows on the run. */
  async unfreeze(run: ConsolidationRun, options: CallOptions): Promise<string | null> {
    try {
      await this.save(run, options, false);
    } catch (err) {
      const failure = `${unfreezeFailed}${this.deps.errorText(err)}`;
      run.error = joinError(dropLine(run.error, unfreezeFailed), failure);
      this.notify();
      return failure;
    }
    run.error = dropLine(dropLine(run.error, unfreezeFailed), nodeMayHoldIt);
    if (run.status === RunStatus.PENDING) {
      run.status = RunStatus.FAILED;
      run.error = 'You unfroze the coins. The transaction may still confirm.';
    }
    this.notify();
    await this.saveOrShow(run, options);
    return null;
  }

  /** Gives the dropped transaction of the run to the node again. A failure shows on the run. */
  async sendAgain(run: ConsolidationRun, options: CallOptions): Promise<string | null> {
    const walletId = this.walletId;
    if (walletId === null || run.txid === null) {
      return 'No wallet is active.';
    }
    run.error = dropLine(run.error, sendAgainFailed);
    this.notify();
    try {
      await this.deps.sendAgain(walletId, run.txid, options);
    } catch (err) {
      const failure = `${sendAgainFailed}${this.deps.errorText(err)}`;
      run.error = joinError(run.error, failure);
      this.notify();
      return failure;
    }
    await this.saveUnsaved(options);
    await this.deps.historyChanged();
    return null;
  }

  /** True when the runs can go: nothing runs and no run holds frozen coins. */
  get canClear(): boolean {
    return !this.running && !this.runs.some((r) => r.coinsFrozen);
  }

  async clear(options: CallOptions): Promise<string | null> {
    if (!this.canClear) {
      return 'some coins are still frozen. Unfreeze them before you clear these runs.';
    }
    await this.saveUnsaved(options);
    const unsaved = this.runs.find((r) => r.unsaved && r.id !== '');
    if (unsaved) {
      return unsaved.error ?? saveFailed;
    }
    const cleared = this.runs;
    try {
      if (this.walletId !== null) {
        await this.deps.replaceRuns(this.walletId, [], options);
      }
    } catch (err) {
      const failure = `${clearFailed}${this.deps.errorText(err)}`;
      if (cleared.length > 0) {
        cleared[0].error = joinError(dropLine(cleared[0].error, clearFailed), failure);
      }
      this.notify();
      return failure;
    }
    if (this.runs === cleared) {
      this.runs = [];
    }
    this.notify();
    return null;
  }

  private async send(walletId: string, run: ConsolidationRun, batch: ConsolidationBatch, options: CallOptions) {
    const chain = this.chain;
    const walletGeneration = this.walletGeneration;
    run.status = RunStatus.SENDING;
    this.notify();

    let address: string;
    try {
      address = await this.deps.newAddress(walletId, addressTypeFor(batch.destinationKind));
    } catch (err) {
      await this.failAndUnfreeze(run, chain, err, options);
      return;
    }
    run.address = address;

    if (this.chain !== chain) {
      run.status = RunStatus.FAILED;
      run.error = frozenOnTheOldChain;
      run.unsaved = true;
      this.notify();
      return;
    }
    if (this.walletGeneration !== walletGeneration) {
      await this.stop(run, options);
      return;
    }

    try {
      await this.save(run, options, false);
    } catch (err) {
      run.status = RunStatus.FAILED;
      run.error = `BitWindow could not release the coins for the send: ${this.deps.errorText(err)}`;
      this.notify();
      await this.saveOrShow(run, options);
      return;
    }
    if (this.chain !== chain) {
      run.status = RunStatus.FAILED;
      run.error = 'The chain changed before the send. BitWindow did not send this transaction.';
      run.unsaved = true;
      this.notify();
      return;
    }
    if (this.walletGeneration !== walletGeneration) {
      await this.stop(run, options);
      return;
    }

    let sentTxid: string | null = null;
    try {
      sentTxid = await this.deps.send(
        {
          walletId,
          address,
          amountSats: BigInt(batch.inputSats),
          feeRate: batch.feeRateSatPerVbyte,
          inputs: batch.inputs,
        },
        options,
      );
      run.txid = sentTxid;
      run.status = RunStatus.PENDING;
    } catch (err) {
      run.status = RunStatus.FAILED;
      run.error = `${this.deps.errorText(err)}\n${nodeMayHoldIt}`;
    }
    this.notify();
    await this.freezeAgain(run, chain, options);
    if (sentTxid === null) {
      this.syncConfirmations();
    } else if (this.chain === chain) {
      await this.readDetails(walletId, run, sentTxid);
      await this.saveOrShow(run, options);
    }
  }

  /** Reads the real size and output of the transaction. Returns whether it pays this wallet, or null on a failed read. */
  private async readDetails(walletId: string, run: ConsolidationRun, txid: string): Promise<boolean | null> {
    try {
      return this.applyDetails(run, await this.deps.details(walletId, txid));
    } catch (err) {
      run.error = joinError(run.error, this.deps.errorText(err));
      this.notify();
      return null;
    }
  }

  private applyDetails(run: ConsolidationRun, details: GetTransactionDetailsResponse): boolean {
    const merged = details.outputs.filter((o) => o.address === run.address);
    const paid = merged.length === 0 ? details.outputs.filter((o) => o.isMine) : merged;
    if (paid.length === 0) {
      return false;
    }
    run.outputSats = paid.reduce((sum, o) => sum + Number(o.valueSats), 0);
    run.vbytes = details.vsizeVbytes;
    this.notify();
    return true;
  }

  private async freezeAgain(run: ConsolidationRun, chain: string, options: CallOptions): Promise<void> {
    if (this.chain !== chain) {
      run.error = joinError(run.error, 'The chain changed before BitWindow could freeze the coins again.');
      run.unsaved = true;
      this.notify();
      return;
    }
    try {
      await this.save(run, options, true);
    } catch (err) {
      run.error = joinError(run.error, `BitWindow could not freeze the coins again: ${this.deps.errorText(err)}`);
    }
    this.notify();
  }

  private async failAndUnfreeze(run: ConsolidationRun, chain: string, err: unknown, options: CallOptions) {
    run.status = RunStatus.FAILED;
    run.error = this.deps.errorText(err);
    if (this.chain !== chain) {
      run.error = `${run.error}\n${frozenOnTheOldChain}`;
      run.unsaved = true;
      this.notify();
      return;
    }
    try {
      await this.save(run, options, false);
    } catch (unfreezeError) {
      run.error = `${run.error}\nBitWindow could not unfreeze the coins: ${this.deps.errorText(unfreezeError)}`;
    }
    this.notify();
  }

  /** Stores the run and its freeze marks. It throws on a failed write, and the run keeps its old marks. */
  private async save(run: ConsolidationRun, options: CallOptions, frozen?: boolean): Promise<void> {
    const marks = frozen ?? run.coinsFrozen;
    const sent = run.toProto(marks);
    try {
      await this.deps.saveRun(sent, options);
    } catch (err) {
      run.unsaved = true;
      throw err;
    }
    run.unsaved = run.status !== sent.status || (run.txid ?? '') !== sent.txid;
    run.coinsFrozen = marks && run.status !== RunStatus.CONFIRMED;
    await this.deps.coinsChanged();
  }

  /** Stores the run. A stopped run gives its coins back. A failure shows on the run. */
  private async saveOrShow(run: ConsolidationRun, options: CallOptions): Promise<boolean> {
    run.error = dropLine(dropLine(run.error, saveFailed), unfreezeFailed);
    let saved = true;
    try {
      await this.save(run, options, run.status === RunStatus.STOPPED ? false : undefined);
    } catch (err) {
      saved = false;
      run.error = joinError(run.error, `${saveFailed}${this.deps.errorText(err)}`);
    }
    this.notify();
    return saved;
  }

  private async stop(run: ConsolidationRun, options: CallOptions): Promise<void> {
    run.status = RunStatus.STOPPED;
    try {
      await this.save(run, options, false);
    } catch (err) {
      run.error = joinError(dropLine(run.error, unfreezeFailed), `${unfreezeFailed}${this.deps.errorText(err)}`);
    }
    this.notify();
  }

  /** Takes a new read of the wallet history. */
  setHistory(entries: TransactionEntry[]): void {
    this.txs = walletTxs(entries);
    this.replacements = replacementsOf(entries);
    void this.load();
    this.syncConfirmations();
  }

  private followReplacements(): void {
    if (this.replacements.size === 0) {
      return;
    }
    for (const run of this.runs) {
      if (run.txid === null || (run.status !== RunStatus.PENDING && run.status !== RunStatus.CONFIRMED)) {
        continue;
      }
      const newest = newestReplacement(run.txid, this.replacements);
      if (newest !== run.txid) {
        void this.follow(run, newest);
      }
    }
  }

  /** Points the run at the transaction that took the place of its own. */
  private async follow(run: ConsolidationRun, txid: string): Promise<void> {
    const walletId = this.walletId;
    if (walletId === null) {
      return;
    }
    run.txid = txid;
    run.coinsFrozen = run.coinsFrozen || run.status === RunStatus.CONFIRMED;
    run.status = RunStatus.PENDING;
    run.unsaved = true;
    this.notify();
    const paysThisWallet = await this.readDetails(walletId, run, txid);
    if (run.txid !== txid) {
      return;
    }
    if (paysThisWallet === false) {
      run.status = RunStatus.FAILED;
      run.error = spentElsewhere;
      run.releaseOnSave = true;
      this.notify();
      return;
    }
    this.syncConfirmations();
  }

  private syncDropped(): void {
    if (this.txs.length === 0) {
      return;
    }
    const dropped = new Set(this.txs.filter((t) => t.notInMempool && !t.abandoned).map((t) => t.txid));
    if (dropped.size === this.dropped.size && [...dropped].every((t) => this.dropped.has(t))) {
      return;
    }
    this.dropped = dropped;
    this.notify();
  }

  private adoptLostSends(): void {
    for (const run of this.runs) {
      const address = run.address;
      if (run.status !== RunStatus.FAILED || run.txid !== null || !address || this.adopting.has(run)) {
        continue;
      }
      const txids = this.txs.filter((t) => t.addresses.has(address)).map((t) => t.txid);
      if (txids.length === 0) {
        continue;
      }
      this.adopting.add(run);
      void this.adopt(run, txids).finally(() => this.adopting.delete(run));
    }
  }

  /** Moves a failed run to the transaction that spends one of its coins: only the reply of its send got lost. */
  private async adopt(run: ConsolidationRun, txids: string[]): Promise<void> {
    const walletId = this.walletId;
    if (walletId === null) {
      return;
    }
    const owner = this.owner;
    for (const txid of txids) {
      let details: GetTransactionDetailsResponse;
      try {
        details = await this.deps.details(walletId, txid);
      } catch (err) {
        const text = this.deps.errorText(err);
        run.error = joinError(dropLine(run.error, text), text);
        this.notify();
        return;
      }
      if (this.owner !== owner || !this.runs.includes(run) || run.txid !== null || run.status !== RunStatus.FAILED) {
        return;
      }
      if (!details.inputs.some((i) => run.outpoints.includes(`${i.prevTxid}:${i.prevVout}`))) {
        continue;
      }
      if (!run.coinsFrozen && details.confirmations <= 0) {
        return;
      }
      run.txid = txid;
      run.status = RunStatus.PENDING;
      run.error = null;
      run.unsaved = true;
      this.applyDetails(run, details);
      this.notify();
      this.syncConfirmations();
      return;
    }
  }

  private syncConfirmations(): void {
    this.followReplacements();
    this.syncDropped();
    if (this.runs.length === 0 || this.txs.length === 0) {
      return;
    }
    this.adoptLostSends();
    const confirmed = new Set(this.txs.filter((t) => t.confirmed).map((t) => t.txid));
    const known = new Set(this.txs.map((t) => t.txid));
    let changed = false;
    for (const run of this.runs) {
      if (run.txid === null) {
        continue;
      }
      const holdsIt = confirmed.has(run.txid);
      if (run.status === RunStatus.PENDING && holdsIt) {
        run.status = RunStatus.CONFIRMED;
        run.coinsFrozen = false;
        run.unsaved = true;
        changed = true;
      } else if (run.status === RunStatus.CONFIRMED && known.has(run.txid) && !holdsIt) {
        run.status = RunStatus.PENDING;
        run.coinsFrozen = true;
        run.unsaved = true;
        changed = true;
      }
    }
    if (changed) {
      this.notify();
    }
  }
}
