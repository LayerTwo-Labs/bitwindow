import { timestampDate } from '@bufbuild/protobuf/wkt';
import { Code, ConnectError } from '@connectrpc/connect';
import { BinaryType } from '@/gen/orchestrator/v1/orchestrator_pb';
import {
  type RestoreWalletBackupProgressStatus,
  type RestoreWalletBackupStep,
  RestoreWalletBackupStepState,
  type WalletBackup,
} from '@/gen/walletmanager/v1/walletmanager_pb';
import { formatTime } from '@/lib/format';
import { wrongPasswordMessage } from '@/lib/transport';

export const backupFileTypes = '.zip,.json';

export const wrongBackupPassword = 'Incorrect password. Please try again.';

export const localBackupsKey = ['walletRestore', 'localBackups'];

/** True when the backend refused the password of a backup. */
export function isWrongBackupPassword(err: unknown): boolean {
  const e = ConnectError.from(err);
  return e.code === Code.Unauthenticated && e.rawMessage === wrongPasswordMessage;
}

export type RestoreStep = { id: string; name: string; started: number; ended: number | null; failed: boolean };

export type RestoreProgress = { steps: RestoreStep[]; current: number };

export const emptyProgress: RestoreProgress = { steps: [], current: -1 };

export function plannedSteps(names: string[], now: number): RestoreProgress {
  return { steps: names.map((name) => ({ id: name, name, started: now, ended: null, failed: false })), current: -1 };
}

/** Ends the current step and starts the next one. */
export function nextStep(p: RestoreProgress, now: number): RestoreProgress {
  const steps = p.steps.map((s, i) => {
    if (i === p.current) {
      return { ...s, ended: now };
    }
    if (i === p.current + 1) {
      return { ...s, started: now };
    }
    return s;
  });
  return { steps, current: p.current + 1 };
}

/** Ends the current step. */
export function endStep(p: RestoreProgress, now: number): RestoreProgress {
  return { ...p, steps: p.steps.map((s, i) => (i === p.current ? { ...s, ended: s.ended ?? now } : s)) };
}

export function failStep(p: RestoreProgress, now: number): RestoreProgress {
  return { ...p, steps: p.steps.map((s, i) => (i === p.current ? { ...s, ended: s.ended ?? now, failed: true } : s)) };
}

/** The plan that the backend sends first in a local restore. */
export function backendPlan(steps: RestoreWalletBackupStep[], now: number): RestoreProgress {
  return { steps: steps.map((s) => ({ id: s.stepId, name: s.name, started: now, ended: null, failed: false })), current: -1 };
}

export type StatusResult = { progress: RestoreProgress; error: string | null; complete: boolean };

/** Applies one status message of a local restore. */
export function applyStatus(p: RestoreProgress, status: RestoreWalletBackupProgressStatus, now: number): StatusResult {
  let progress = p;
  let error: string | null = status.error || null;
  const index = status.stepId ? p.steps.findIndex((s) => s.id === status.stepId) : -1;
  if (index >= 0) {
    const update = (change: (s: RestoreStep) => RestoreStep) => ({
      steps: p.steps.map((s, i) => (i === index ? change(s) : s)),
      current: index,
    });
    switch (status.state) {
      case RestoreWalletBackupStepState.STARTED:
        progress = update((s) => ({ ...s, started: now, ended: null, failed: false }));
        break;
      case RestoreWalletBackupStepState.COMPLETED:
        progress = update((s) => ({ ...s, ended: s.ended ?? now }));
        break;
      case RestoreWalletBackupStepState.FAILED:
        progress = update((s) => ({ ...s, ended: s.ended ?? now, failed: true }));
        error = status.error || 'Restore failed';
        break;
    }
  }
  if (status.complete) {
    progress = endStep(progress, now);
  }
  return { progress, error, complete: status.complete };
}

export function binaryName(binary: BinaryType): string {
  switch (binary) {
    case BinaryType.BITCOIND:
      return 'Bitcoin Core';
    case BinaryType.THUNDER:
      return 'Thunder';
    case BinaryType.ZSIDE:
      return 'ZSide';
    case BinaryType.BITNAMES:
      return 'BitNames';
    case BinaryType.BITASSETS:
      return 'BitAssets';
    case BinaryType.TRUTHCOIN:
      return 'Truthcoin';
    case BinaryType.PHOTON:
      return 'Photon';
    case BinaryType.COINSHIFT:
      return 'CoinShift';
    case BinaryType.SIDEPOT:
      return 'Sidepot';
    default:
      return BinaryType[binary] ?? `${binary}`;
  }
}

/** The date of a local backup, else its source name, else its id. */
export function backupLabel(backup: WalletBackup): string {
  if (backup.createdAt) {
    return formatTime(timestampDate(backup.createdAt));
  }
  return backup.sourceName || backup.backupId;
}

type Coin = (sats: bigint) => string;

function amount(coin: Coin, confirmed: bigint, pending: bigint): string {
  return pending === 0n ? coin(confirmed) : `${coin(confirmed)} + ${coin(pending)} pending`;
}

export function backupBalance(backup: WalletBackup, coin: Coin): string {
  if (backup.latestKnownBalance.length === 0) {
    return 'Balance unavailable';
  }
  const sum = (pick: (b: (typeof backup.latestKnownBalance)[number]) => bigint) =>
    backup.latestKnownBalance.reduce((total, b) => total + pick(b), 0n);
  return amount(
    coin,
    sum((b) => b.confirmedSats),
    sum((b) => b.pendingSats),
  );
}

export function balanceBreakdown(backup: WalletBackup, coin: Coin): string {
  if (backup.latestKnownBalance.length === 0) {
    return 'No latestKnownBalance metadata';
  }
  return backup.latestKnownBalance
    .map((b) => `${b.displayName || binaryName(b.binary)}: ${amount(coin, b.confirmedSats, b.pendingSats)}`)
    .join(' · ');
}

/** The grey line of a local backup: why it is not valid, or its balance. */
export function backupLine(backup: WalletBackup, coin: Coin): string {
  if (!backup.valid) {
    return backup.errorMessage;
  }
  if (backup.latestKnownBalance.length === 0) {
    return backupBalance(backup, coin);
  }
  if (backup.latestKnownBalance.length === 1) {
    return balanceBreakdown(backup, coin);
  }
  return `${backupBalance(backup, coin)} · ${balanceBreakdown(backup, coin)}`;
}
