import type { GetWithdrawalsResponse } from '@/gen/explorer/v1/explorer_pb';
import type { BinaryStatusMsg } from '@/gen/orchestrator/v1/orchestrator_pb';
import type { NodeStatus } from '@/lib/sidechains';

/** The blocks after a failed bundle before the chain proposes the next one. */
export const withdrawalBundleFailureGap = 4;

/** "1 block", "3 peers". A negative value counts as 0. */
export function formatTimeDifference(value: number, unit: string): string {
  const n = Math.max(value, 0);
  return `${n} ${unit}${n === 1 ? '' : 's'}`;
}

/** An age in whole long units, as the Qt wallet words it: "3 seconds", "2 hours", "1 year and 4 weeks". */
export function niceTimeOffset(ageMs: number): string {
  const hour = 3600;
  const day = 24 * hour;
  const week = 7 * day;
  const year = 31556952;
  const secs = Math.max(Math.floor(ageMs / 1000), 0);
  if (secs < 60) {
    return formatTimeDifference(secs, 'second');
  }
  if (secs < 2 * hour) {
    return formatTimeDifference(Math.floor(secs / 60), 'minute');
  }
  if (secs < 2 * day) {
    return formatTimeDifference(Math.floor(secs / hour), 'hour');
  }
  if (secs < 2 * week) {
    return formatTimeDifference(Math.floor(secs / day), 'day');
  }
  if (secs < year) {
    return formatTimeDifference(Math.floor(secs / week), 'week');
  }
  return `${formatTimeDifference(Math.floor(secs / year), 'year')} and ${formatTimeDifference(Math.floor((secs % year) / week), 'week')}`;
}

/**
 * The bundle text of a chain's status card, as the Qt sidechain wallet words it; null before the node answered.
 * current is the chain's bundle in txid order. unjudged is true when the node cannot say whether a bundle the
 * mainchain votes on is its own.
 */
export function bundleBanner({
  own,
  current,
  blockCount,
  unjudged,
}: {
  own: GetWithdrawalsResponse | undefined;
  current: string | null;
  blockCount: number | null;
  unjudged: boolean;
}): string | null {
  if (!own) {
    return null;
  }
  if (current !== null) {
    return `Bundle: ${current}`;
  }
  if (own.bundle?.present) {
    return 'Bundle: Pending';
  }
  if (unjudged) {
    return 'Bundle: Unknown';
  }
  if (own.lastFailedHeight > 0) {
    const wait = blockCount === null ? 0 : own.lastFailedHeight + withdrawalBundleFailureGap - blockCount;
    return wait > 0 ? `Bundle: None right now. Next in: ${wait} blocks.` : 'Bundle: None right now. Waiting for withdrawals.';
  }
  return 'Bundle: None yet. Waiting for withdrawals.';
}

/** The state of the node of a chain, or null while it runs. */
export function chainNodeState(binary: BinaryStatusMsg): string | null {
  if (binary.connected) {
    return null;
  }
  if (binary.initializing) {
    return 'Node starting';
  }
  return binary.startupError ? `Node failed to start: ${binary.startupError}` : 'Node stopped';
}

/** The next step of a chain node that does not run or start, or the work it does. A null action means wait. */
export type NodeStep = { label: string; action: 'start' | 'download' | null };

/** The next step of a chain node, or null while it runs, starts, or cannot start. canStart is false where the web cannot start nodes. */
export function chainNodeStep(binary: BinaryStatusMsg, title: string, status: NodeStatus, downloading: boolean, canStart: boolean): NodeStep | null {
  if (downloading) {
    return { label: [status.label, status.detail].filter(Boolean).join(' '), action: null };
  }
  if (binary.stopping || (binary.initializing && !binary.connected)) {
    return { label: status.label, action: null };
  }
  if (binary.connected || !canStart) {
    return null;
  }
  if (!binary.downloaded) {
    return { label: `Download ${title}`, action: 'download' };
  }
  return binary.unavailable ? null : { label: `Start ${title}`, action: 'start' };
}
