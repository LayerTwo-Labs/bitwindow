import { ConnectError } from '@connectrpc/connect';

/** Blocks a coinbase needs on top of it before the wallet can spend it. */
export const coinbaseMaturity = 101;
const bootstrapChunk = 20;

/** The tip height of a sync snapshot. A snapshot with no answer gives coinbase maturity, so it starts no bootstrap. */
export function chainHeight(sync: { blocks: number; error: string } | undefined): number {
  return sync && sync.error === '' ? sync.blocks : coinbaseMaturity;
}

export type RegtestMinerDeps = {
  /** Mines blocks to an address and returns when they connect. */
  mine: (address: string, blocks: number) => Promise<void>;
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
   * Mines one block. Below coinbase maturity, it first mines the missing blocks.
   * Throws when a block fails; a call while a block is in flight does nothing.
   */
  async mineOne(): Promise<void> {
    if (this.state.mining) {
      return;
    }
    this.set({ mining: true, error: null });
    try {
      const address = await this.deps.address();
      const height = this.deps.height ? await this.deps.height() : coinbaseMaturity;
      // Small calls stay inside the response timeout of the daemon.
      for (let left = coinbaseMaturity - height; left > 0; left -= bootstrapChunk) {
        await this.mineBlocks(address, Math.min(bootstrapChunk, left));
      }
      await this.mineBlocks(address, 1);
    } finally {
      this.set({ mining: false });
    }
  }

  private async mineBlocks(address: string, blocks: number) {
    await this.deps.mine(address, blocks);
    this.set({ blocksFound: this.state.blocksFound + blocks });
    this.deps.mined?.();
  }

  /** Starts the timer. Each tick mines one block. */
  startAutoMine() {
    this.set({ autoMine: true, error: null });
    this.restart();
  }

  stopAutoMine() {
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

  /** Stops the timer. */
  dispose() {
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

  /** Mines one block, as mineOne does, and puts a failure in the state. */
  async mineNow(): Promise<void> {
    try {
      await this.mineOne();
    } catch (err) {
      this.set({ error: `Could not mine a block: ${ConnectError.from(err).rawMessage}` });
    }
  }

  private async tick() {
    if (!this.state.autoMine || this.state.mining) {
      return;
    }
    await this.mineNow();
  }
}
