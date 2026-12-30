import type { BitName } from '@/gen/web/v1/bitnames_pb';
import { type MaturingDeposit, sameDeposit } from '@/lib/deposit-maturity';
import type { L1Tx } from '@/lib/l1';
import { depositDestinationAddress, formatDepositAddress } from '@/lib/sidechains';
import { depositMaturity } from '@/lib/wallet/thunder-maturity';

/** The BitNames sidechain slot. */
export const bitnamesSlot = 2;

/** A nickname that an L1 deposit can pay. */
export interface PayTarget {
  name: string;
  /** 20 owner address bytes. */
  owner: Uint8Array;
}

/** The target of a pay to `name`. Null while nobody holds the name. */
export function payTargetOf(name: string, record: BitName | undefined): PayTarget | null {
  return record && record.owner.length === 20 ? { name, owner: record.owner } : null;
}

/** The deposit address of the owner of the target: "s2_<base58>_<checksum>". */
export function payDepositAddress(ownerText: string): string {
  return formatDepositAddress(ownerText, bitnamesSlot);
}

/**
 * The L1 blocks a deposit has toward its maturity, 0 to `depositMaturity`. A deposit with no known L1 height is
 * older than the L1 index and mature.
 */
export function depositBlocks(depositL1Height: number | undefined, l1Tip: number): number {
  if (depositL1Height === undefined) {
    return depositMaturity;
  }
  return Math.min(depositMaturity, Math.max(0, l1Tip - depositL1Height));
}

/** BitNames lets the next block spend a deposit with `depositMaturity` blocks. */
export function depositMature(blocks: number): boolean {
  return blocks >= depositMaturity;
}

/** "Waiting (12 of 50 blocks)". */
export function depositWaitText(blocks: number): string {
  return `Waiting (${blocks} of ${depositMaturity} blocks)`;
}

/**
 * True for an L1 deposit to an own BitNames address that BitNames does not let spend yet: from its broadcast until it
 * is `depositMaturity` blocks deep. `own` holds the base58 BitNames addresses of the wallet.
 */
export function pegWaits(tx: L1Tx, own: ReadonlySet<string>): boolean {
  return (
    tx.depositSlot === bitnamesSlot &&
    !tx.abandoned &&
    !tx.notInMempool &&
    tx.confirmations <= depositMaturity &&
    own.has(depositDestinationAddress(tx.depositAddress))
  );
}

/** The deposit step of a nickname claim: coins on BitNames, a deposit that matures, or no coins. */
export type NicknameDeposit =
  | { kind: 'none' }
  | { kind: 'waiting'; sats: bigint; blocks: number }
  | { kind: 'ready'; sats: bigint };

/**
 * The deposit step from the spendable BitNames coins, the maturing deposit outputs and the waiting L1 pegs. The coins
 * are ready from `claimSats`, the cost of a claim. A waiting deposit is the one that matures first. A peg with no
 * deposit output yet waits for the full maturity.
 */
export function nicknameDeposit(
  confirmedSats: bigint,
  claimSats: bigint,
  maturing: MaturingDeposit[],
  pegs: L1Tx[],
): NicknameDeposit {
  if (confirmedSats >= claimSats) {
    return { kind: 'ready', sats: confirmedSats };
  }
  const waiting = [
    ...maturing.map((m) => ({ sats: m.output.valueSats, blocks: m.blocks })),
    ...pegs
      .filter((tx) => !maturing.some((m) => sameDeposit(m.output, tx.txid)))
      .map((tx) => ({ sats: -tx.netSats - tx.feeSats, blocks: depositMaturity - Math.max(0, tx.confirmations - 1) })),
  ].sort((a, b) => a.blocks - b.blocks);
  return waiting.length === 0 ? { kind: 'none' } : { kind: 'waiting', ...waiting[0] };
}

/** The Getting started line of the nickname card. */
export function nicknameCardDetail(deposit: NicknameDeposit): string {
  switch (deposit.kind) {
    case 'none':
      return 'Deposit to BitNames first';
    case 'waiting':
      return deposit.blocks === 1 ? 'Coins ready in 1 block' : `Coins ready in ${deposit.blocks} blocks`;
    case 'ready':
      return 'Your name on BitNames';
  }
}
