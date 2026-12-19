import { Code, ConnectError } from '@connectrpc/connect';

export type CallOptions = { headers?: Record<string, string> };

/** Blocks a coinbase needs on top of it before the wallet can spend it. */
export const coinbaseMaturity = 101;
const bootstrapChunk = 20;

/** The tip height of a sync snapshot. A snapshot with no answer gives coinbase maturity, so it starts no bootstrap. */
export function chainHeight(sync: { blocks: number; error: string } | undefined): number {
  return sync && sync.error === '' ? sync.blocks : coinbaseMaturity;
}

export type RegtestMinerDeps = {
  /** Mines blocks to an address and returns when they connect. */
  mine: (address: string, blocks: number, options: CallOptions) => Promise<void>;
  /** The current receive address of the wallet. */
  address: () => Promise<string>;
  /** Runs after each mined block. */
  mined?: () => void;
  /** The height of the chain tip. */
  height?: () => Promise<number>;
};

export type RegtestMinerState = {
  mining: boolean;
  error: string | null;
  blocksFound: number;
  autoMine: boolean;
  intervalSeconds: number;
};

/** Mines regtest blocks to the wallet, on demand or on a timer. */
export class RegtestMiner {
  private state: RegtestMinerState = {
    mining: false,
    error: null,
    blocksFound: 0,
    autoMine: false,
    intervalSeconds: 60,
  };
  private listeners = new Set<() => void>();
  private timer: ReturnType<typeof setInterval> | null = null;
  private autoOptions: CallOptions | null = null;

  constructor(private readonly deps: RegtestMinerDeps) {}

  subscribe = (listener: () => void): (() => void) => {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  };

  snapshot = (): RegtestMinerState => this.state;

  private set(next: Partial<RegtestMinerState>) {
    this.state = { ...this.state, ...next };
    for (const listener of this.listeners) {
      listener();
    }
  }

  /**
   * Mines one block with the wallet password. Below coinbase maturity, it first mines the missing blocks.
   * Throws when a block fails; a call while a block is in flight does nothing.
   */
  async mineOne(options: CallOptions): Promise<void> {
    if (this.state.mining) {
      return;
    }
    this.set({ mining: true, error: null });
    try {
      const address = await this.deps.address();
      const height = this.deps.height ? await this.deps.height() : coinbaseMaturity;
      // Small calls stay inside the response timeout of the daemon.
      for (let left = coinbaseMaturity - height; left > 0; left -= bootstrapChunk) {
        await this.mineBlocks(address, Math.min(bootstrapChunk, left), options);
      }
      await this.mineBlocks(address, 1, options);
    } finally {
      this.set({ mining: false });
    }
  }

  private async mineBlocks(address: string, blocks: number, options: CallOptions) {
    await this.deps.mine(address, blocks, options);
    this.set({ blocksFound: this.state.blocksFound + blocks });
    this.deps.mined?.();
  }

  /** Starts the timer with the wallet password. Each tick mines one block. */
  startAutoMine(options: CallOptions) {
    this.autoOptions = options;
    this.set({ autoMine: true, error: null });
    this.restart();
  }

  stopAutoMine() {
    this.autoOptions = null;
    this.set({ autoMine: false });
    this.restart();
  }

  setIntervalSeconds(seconds: number) {
    const next = Math.max(1, Math.floor(seconds));
    if (next === this.state.intervalSeconds) {
      return;
    }
    this.set({ intervalSeconds: next });
    this.restart();
  }

  /** Stops the timer and forgets the password. */
  dispose() {
    this.autoOptions = null;
    if (this.timer) {
      clearInterval(this.timer);
      this.timer = null;
    }
  }

  private restart() {
    if (this.timer) {
      clearInterval(this.timer);
      this.timer = null;
    }
    if (!this.state.autoMine) {
      return;
    }
    this.timer = setInterval(() => void this.tick(), this.state.intervalSeconds * 1000);
  }

  private async tick() {
    const options = this.autoOptions;
    if (!options || this.state.mining) {
      return;
    }
    try {
      await this.mineOne(options);
    } catch (err) {
      const e = ConnectError.from(err);
      this.set({ error: `Could not mine a block: ${e.rawMessage}` });
      // Each wrong password is a strike against the web session.
      if (e.code === Code.PermissionDenied) {
        this.stopAutoMine();
      }
    }
  }
}
