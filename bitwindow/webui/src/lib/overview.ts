import type { Block, RecentTransaction } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import type { BinaryStatusMsg, ChainSync } from '@/gen/orchestrator/v1/orchestrator_pb';
import type { Tone } from '@/lib/l1';
import { type AppMode, appMode } from '@/lib/mode';

export type ChainActivity = { kind: 'block'; block: Block } | { kind: 'tx'; tx: RecentTransaction };

export function activityId(row: ChainActivity): string {
  return row.kind === 'block' ? `block:${row.block.hash}` : `tx:${row.tx.txid}`;
}

export function activityHash(row: ChainActivity): string {
  return row.kind === 'block' ? row.block.hash : row.tx.txid;
}

export function activityTime(row: ChainActivity): Date {
  const time = row.kind === 'block' ? row.block.blockTime : row.tx.time;
  return new Date(Number(time?.seconds ?? 0n) * 1000);
}

/** A mempool transaction is above each block. */
function height(row: ChainActivity): number {
  if (row.kind === 'block') {
    return row.block.height;
  }
  return row.tx.confirmedInBlock === undefined || row.tx.confirmedInBlock === 0 ? 2 ** 32 : row.tx.confirmedInBlock;
}

/** Mempool transactions first, then each block from the tip down, above the transactions it confirms. */
export function chainActivity(blocks: Block[], txs: RecentTransaction[]): ChainActivity[] {
  const rows: ChainActivity[] = [
    ...blocks.map((block) => ({ kind: 'block' as const, block })),
    ...txs.map((tx) => ({ kind: 'tx' as const, tx })),
  ];
  return rows
    .map((row, index) => ({ row, index }))
    .sort((a, b) => {
      const byHeight = height(b.row) - height(a.row);
      if (byHeight !== 0) {
        return byHeight;
      }
      const byKind = (a.row.kind === 'block' ? 0 : 1) - (b.row.kind === 'block' ? 0 : 1);
      return byKind !== 0 ? byKind : a.index - b.index;
    })
    .map(({ row }) => row);
}

/** The first and last 8 characters of hash. */
export function shortHash(hash: string): string {
  return hash.length <= 19 ? hash : `${hash.slice(0, 8)}...${hash.slice(-8)}`;
}

/** The fee of a transaction as a rate, or in sats when its size is unknown. */
export function feeText(tx: RecentTransaction): string {
  return feeRateText(tx.feeSats, tx.virtualSize);
}

/** A fee as a rate, or in sats when the size is 0. */
export function feeRateText(feeSats: bigint, vsize: number): string {
  const sats = Number(feeSats);
  if (vsize === 0) {
    return `${sats} ${sats === 1 ? 'sat' : 'sats'}`;
  }
  const rate = sats / vsize;
  return `${rate.toFixed(rate < 10 ? 1 : 0)} sat/vB`;
}

export function activityWhat(row: ChainActivity): string {
  if (row.kind === 'block') {
    return `Block ${row.block.height}`;
  }
  return row.tx.confirmedInBlock ? 'Transaction' : 'Mempool tx';
}

export function activityDetail(row: ChainActivity): string {
  if (row.kind === 'block') {
    return `${row.block.txCount} ${row.block.txCount === 1 ? 'tx' : 'txs'}`;
  }
  return feeText(row.tx);
}

export type SoftFork = {
  name: string;
  bips: string;
  summary: string;
  rules: string[];
  binaryName: string;
  byDefault: boolean;
  comingSoon: boolean;
};

export const softForks: SoftFork[] = [
  {
    name: 'BIP300301',
    bips: 'Drivechain · BIP 300, BIP 301',
    summary: 'Sidechains: deposits, withdrawals that miners vote on, and blind merged mining.',
    rules: ['Sidechain slots', 'Deposits', 'Withdrawal bundles', 'Blind merged mining'],
    binaryName: 'bip300301_enforcer',
    byDefault: true,
    comingSoon: false,
  },
  {
    name: 'BIP360+',
    bips: 'Post-quantum and covenants · BIP 360, 347, 119, 345',
    summary: 'Post-quantum P2QH outputs, and the CAT, CTV and VAULT opcodes in Taproot leaves.',
    rules: [
      'ML-DSA-65',
      'ML-DSA-87',
      'SLH-DSA-SHA2-192s',
      'SLH-DSA-SHAKE-256s',
      'OP_CAT',
      'OP_CHECKTEMPLATEVERIFY',
      'OP_VAULT',
    ],
    binaryName: 'bip360p_enforcer',
    byDefault: false,
    comingSoon: true,
  },
];

/** True when the status detail of the fork opens the remote enforcer dialog. */
export function remoteEnforcerEditable(fork: SoftFork, full: boolean, mode: AppMode = appMode): boolean {
  return mode === 'node' && fork.name === 'BIP300301' && !full;
}

export type ForkStatus = { label: string; detail?: string; tone: Tone };

const remoteEnforcerDetail = 'Remote enforcer';

function syncStatus(sync: ChainSync, source: string | null): ForkStatus {
  if (sync.headers > sync.blocks) {
    return { label: 'Syncing', detail: `${sync.blocks} of ${sync.headers}`, tone: 'warning' };
  }
  const detail = [source, sync.blocks > 0 ? `block ${sync.blocks}` : null].filter((p) => p !== null);
  return { label: 'Enforcing', detail: detail.length ? detail.join(' · ') : undefined, tone: 'success' };
}

/** The state of the enforcer of a soft fork, from the node mode, the binaries and the enforcer sync. */
export function softForkStatus(
  fork: SoftFork,
  node: { full: boolean; remoteEnforcerAvailable: boolean },
  enforcer: BinaryStatusMsg | undefined,
  sync: ChainSync | undefined,
): ForkStatus {
  if (fork.comingSoon) {
    return { label: 'Coming soon', tone: 'neutral' };
  }
  if (!node.full) {
    if (!node.remoteEnforcerAvailable) {
      return { label: 'Off', detail: remoteEnforcerDetail, tone: 'neutral' };
    }
    if (sync?.error) {
      return { label: 'Not reachable', detail: sync.error, tone: 'error' };
    }
    if (!sync) {
      return { label: 'Connecting', detail: remoteEnforcerDetail, tone: 'warning' };
    }
    return syncStatus(sync, remoteEnforcerDetail);
  }
  if (!enforcer) {
    return { label: 'Not running', tone: 'neutral' };
  }
  if (enforcer.stopping) {
    return { label: 'Stopping', tone: 'warning' };
  }
  if (enforcer.connected) {
    return sync && !sync.error ? syncStatus(sync, null) : { label: 'Enforcing', tone: 'success' };
  }
  if (enforcer.initializing) {
    return { label: 'Starting', tone: 'warning' };
  }
  const error = enforcer.connectionError || enforcer.startupError;
  if (error) {
    return { label: 'Not running', detail: error, tone: 'error' };
  }
  return { label: 'Not running', tone: 'neutral' };
}
