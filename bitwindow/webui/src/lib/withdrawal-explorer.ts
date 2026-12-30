import type { WithdrawalBundle } from '@/gen/drivechain/v1/drivechain_pb';
import type { WithdrawalBundle as ChainBundle, Withdrawal } from '@/gen/explorer/v1/explorer_pb';
import { groupThousands } from '@/lib/format';
import { bundlePayout, sameWithdrawalHash, txidOrder } from '@/lib/sidechain-admin';

/** The two views of Withdrawal Explorer. */
export type WithdrawalView = 'bundle' | 'next';

export const withdrawalViews: { id: WithdrawalView; label: string }[] = [
  { id: 'bundle', label: 'Bundle Explorer' },
  { id: 'next', label: 'Next Bundle' },
];

export function parseWithdrawalView(text: string | null): WithdrawalView {
  return text === 'next' ? 'next' : 'bundle';
}

/** The mainchain wBytes of one withdrawal output. */
export const withdrawalOutputWeight = 136;

export const bundleSearchHint = 'Enter a withdrawal bundle hash and press enter';

export const candidateNote = `Sorted by mainchain fee. Each withdrawal uses ${withdrawalOutputWeight} mainchain wBytes.`;

export const mainchainBundlesNote = 'This node cannot list its own bundles. These are the bundles the mainchain saw.';

/** "1 506 of 6 048", the votes alone without a threshold, or "—" without votes. */
export function bundleVotes(votes: number | null, threshold: number): string {
  if (votes === null) {
    return '—';
  }
  return threshold > 0 ? `${groupThousands(votes)} of ${groupThousands(threshold)}` : groupThousands(votes);
}

/** The bundle that the explorer shows, in txid order: the selected one, else the chain's own, else null. */
export function shownBundleId(selected: string | null, current: string | null, records: WithdrawalBundle[]): string | null {
  if (selected === null) {
    return current;
  }
  const record = records.find((r) => sameWithdrawalHash(r.m6id, selected));
  return record ? txidOrder(record.m6id) : selected.trim().toLowerCase();
}

/** The chain's bundle in txid order: the one its node builds, else one the mainchain votes on that its node built. */
export function currentBundle(own: ChainBundle | undefined, real: string[]): string | null {
  if (own?.present && own.m6id !== '') {
    return own.m6id;
  }
  return real[0] ?? null;
}

export function shownBundleTitle(shown: string | null, selected: string | null): string {
  return shown === null ? 'No Bundle' : selected === null ? 'Current Bundle' : 'Selected Bundle';
}

export function mainchainStatusLabel(status: string): string {
  switch (status) {
    case 'pending':
      return 'Waiting for votes';
    case 'failed':
      return 'Failed';
    default:
      return 'Paid out';
  }
}

/** The mainchain status of the bundle m6id, as the Qt wallet words it. */
export function bundleStatusText({
  m6id,
  record,
  votes,
  threshold,
  current,
}: {
  m6id: string;
  record: WithdrawalBundle | undefined;
  votes: number | null;
  threshold: number;
  current: string | null;
}): string {
  if (votes !== null) {
    return `${bundleVotes(votes, threshold)} ACKs`;
  }
  if (record) {
    return mainchainStatusLabel(record.status);
  }
  return current !== null && sameWithdrawalHash(m6id, current) ? 'Pending proposal' : '—';
}

/** The count and total of a payout, from the M6 transaction, or from contents while the mainchain paid none. */
export function bundlePayoutFigures(
  record: WithdrawalBundle | undefined,
  contents: ChainBundle | undefined,
): { count: string; totalSats: bigint | null; error: boolean } {
  if (!record || record.transactionHex === '') {
    if (!contents?.present) {
      return { count: '—', totalSats: null, error: false };
    }
    return { count: `${contents.withdrawals.length}`, totalSats: contents.totalValueSats, error: false };
  }
  try {
    const payout = bundlePayout(record.transactionHex);
    return { count: `${payout.count}`, totalSats: payout.totalSats, error: false };
  } catch (e) {
    return { count: `Cannot read: ${(e as Error).message}`, totalSats: null, error: true };
  }
}

/** The facts of one bundle, as label and value. amount formats sats with the unit. */
export function bundleFigures({
  shown,
  record,
  contents,
  status,
  amount,
}: {
  shown: string | null;
  record: WithdrawalBundle | undefined;
  contents: ChainBundle | undefined;
  status: string;
  amount: (sats: bigint) => string;
}): [string, string][] {
  const known = contents?.present ? contents : null;
  const payout = shown === null ? null : bundlePayoutFigures(record, contents);
  const total = payout === null ? '—' : payout.error ? 'Cannot read' : payout.totalSats === null ? '—' : amount(payout.totalSats);
  return [
    ['Height Created', known ? groupThousands(known.heightCreated) : '—'],
    ['Withdrawals', payout?.count ?? '—'],
    ['Mainchain Status', status],
    ['Total Mainchain Fees', known ? amount(known.totalMainFeesSats) : '—'],
    ['Total Transaction Size', known ? `${groupThousands(known.totalWeight)} wBytes` : '—'],
    ['Total Withdrawal Amount', total],
  ];
}

/** Why the explorer shows no withdrawals of a bundle. ownKnown is true once the node answered and judged every voted bundle. */
export function noBundledText({
  shown,
  ownKnown,
  ownError,
  contents,
  contentsError,
}: {
  shown: string | null;
  ownKnown: boolean;
  ownError: string | null;
  contents: ChainBundle | undefined;
  contentsError: string | null;
}): string {
  if (shown === null) {
    return ownKnown ? 'None yet. Waiting for withdrawals.' : (ownError ?? 'Reading the bundle from the node');
  }
  return contents === undefined && contentsError === null ? 'Reading the withdrawals' : 'No withdrawals in the bundle';
}

/** The key of one withdrawal, to find it in a bundle. */
export function withdrawalKey(mainAddress: string, valueSats: bigint, mainFeeSats: bigint): string {
  return `${mainAddress}:${valueSats}:${mainFeeSats}`;
}

type Payout = { mainAddress: string; valueSats: bigint; mainFeeSats: bigint };

type Output = { address?: unknown; content?: unknown };

function payoutOf(output: Output): Payout | null {
  const content = output.content;
  if (typeof content !== 'object' || content === null) {
    return null;
  }
  const { Withdrawal, BitcoinWithdrawal } = content as { Withdrawal?: unknown; BitcoinWithdrawal?: unknown };
  const payout = (Withdrawal ?? BitcoinWithdrawal) as
    | { main_address: string; value_sats?: number; value?: number; main_fee_sats?: number; main_fee?: number }
    | undefined;
  if (typeof payout !== 'object' || payout === null) {
    return null;
  }
  return {
    mainAddress: payout.main_address,
    valueSats: BigInt(payout.value_sats ?? payout.value ?? 0),
    mainFeeSats: BigInt(payout.main_fee_sats ?? payout.main_fee ?? 0),
  };
}

function spendOutputs(spent: unknown): Output[] {
  if (!Array.isArray(spent)) {
    throw new Error('the bundle has no spend_utxos list');
  }
  return spent.map((pair) => {
    if (!Array.isArray(pair) || pair.length !== 2 || typeof pair[0] !== 'object' || typeof pair[1] !== 'object') {
      throw new Error('a spend_utxos entry is not an [outpoint, output] pair');
    }
    return pair[1] as Output;
  });
}

/** The keys of the withdrawals in a node's pending bundle JSON that pay from one of walletAddresses. */
export function myBundleWithdrawals(bundleJson: string, walletAddresses: Set<string>): string[] {
  const bundle: unknown = JSON.parse(bundleJson);
  if (typeof bundle !== 'object' || bundle === null) {
    return [];
  }
  const out: string[] = [];
  for (const output of spendOutputs((bundle as { spend_utxos?: unknown }).spend_utxos)) {
    if (typeof output.address !== 'string' || !walletAddresses.has(output.address)) {
      continue;
    }
    const payout = payoutOf(output);
    if (payout) {
      out.push(withdrawalKey(payout.mainAddress, payout.valueSats, payout.mainFeeSats));
    }
  }
  return out;
}

/** The withdrawals that wait for the next bundle, or with mine the ones of this wallet. */
export function candidateWithdrawals(next: ChainBundle | undefined, mine: string[] | null): Withdrawal[] {
  if (!next?.present) {
    return [];
  }
  if (mine === null) {
    return next.withdrawals;
  }
  const left = new Map<string, number>();
  for (const key of mine) {
    left.set(key, (left.get(key) ?? 0) + 1);
  }
  return next.withdrawals.filter((row) => {
    const key = withdrawalKey(row.mainAddress, row.valueSats, row.mainFeeSats);
    const count = left.get(key) ?? 0;
    if (count > 0) {
      left.set(key, count - 1);
      return true;
    }
    return false;
  });
}

/** Why the next bundle shows no withdrawals. */
export function noCandidatesText({ read, mineOnly, present }: { read: boolean; mineOnly: boolean; present: boolean }): string {
  if (!read) {
    return 'Reading the next bundle';
  }
  return mineOnly && present ? 'None of your withdrawals is in the next bundle' : 'Waiting for withdrawals.';
}

/** One withdrawal bundle the chain built, from its node's list_withdrawal_bundles. */
export type OwnBundle = {
  /** In txid order. */
  m6id: string;
  heightCreated: number;
  status: string;
  count: number;
  totalSats: bigint;
};

/** Reads a list_withdrawal_bundles answer. */
export function ownBundleHistory(resultJson: string): OwnBundle[] {
  const list: unknown = JSON.parse(resultJson);
  if (!Array.isArray(list)) {
    throw new Error('the bundle list is not a list');
  }
  return list.map((item) => {
    if (typeof item !== 'object' || item === null) {
      throw new Error('a bundle is not an object');
    }
    const { bundle, m6id, height_created, status } = item as {
      bundle?: { spend_utxos?: unknown };
      m6id: string;
      height_created: number;
      status: string;
    };
    let count = 0;
    let totalSats = 0n;
    for (const output of spendOutputs(bundle?.spend_utxos)) {
      const payout = payoutOf(output);
      if (payout) {
        count++;
        totalSats += payout.valueSats;
      }
    }
    return { m6id, heightCreated: height_created, status, count, totalSats };
  });
}

/** The Bundle History word for a node status, as the Qt sidechain wallet words it. */
export function ownBundleStatusLabel(status: string): string {
  switch (status) {
    case 'Pending':
      return 'Created';
    case 'Confirmed':
      return 'Spent';
    case 'SubmittedUnexpected':
      return 'Submitted Unexpectedly';
    default:
      return status;
  }
}

/** True when an RPC error says that the node does not serve the method. */
export function nodeLacksMethod(message: string): boolean {
  return message.includes('-32601');
}
