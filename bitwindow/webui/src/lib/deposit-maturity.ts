import type { ReceiptStep } from '@/components/modern/receipt';
import type { ChainEntry } from '@/lib/chain-home';
import { l1BlockMinutes } from '@/lib/moves';
import { fromHex, toHex } from '@/lib/wallet/bytes';
import type { DepositOutput } from '@/lib/wallet/types';

/** The L1 blocks until the sidechain lets the next block spend a deposit, 0 for a spendable one. */
export function blocksLeft(output: DepositOutput, l1Tip: number): number {
  return output.spendableL1Height === undefined ? 0 : Math.max(0, output.spendableL1Height - l1Tip);
}

/** The time that blocks L1 blocks take: "about 40 min", or "about 3 h" at 60 minutes or more. */
export function aboutTime(blocks: number): string {
  const minutes = blocks * l1BlockMinutes;
  return minutes < 60 ? `about ${minutes} min` : `about ${Math.round(minutes / 60)} h`;
}

/** "1.0000,0000 ECX ready in 46 blocks (about 8 h)". */
export function maturingText(amount: string, blocks: number): string {
  return `${amount} ready in ${blocks} blocks (${aboutTime(blocks)})`;
}

/** A deposit output that the sidechain does not let spend yet. */
export interface MaturingDeposit {
  output: DepositOutput;
  blocks: number;
}

/** The deposit outputs that still mature. */
export function maturingDeposits(outputs: DepositOutput[], l1Tip: number): MaturingDeposit[] {
  return outputs.flatMap((output) => {
    const blocks = blocksLeft(output, l1Tip);
    return blocks > 0 ? [{ output, blocks }] : [];
  });
}

/** The deposit of the Home card: the only maturing deposit. Null for none, and for more than one. */
export function cardDeposit(outputs: DepositOutput[], l1Tip: number): MaturingDeposit | null {
  const maturing = maturingDeposits(outputs, l1Tip);
  return maturing.length === 1 ? maturing[0] : null;
}

/** True when txid, hex in either byte order, names the L1 deposit of output. */
export function sameDeposit(output: DepositOutput, txid: string): boolean {
  return output.txid === txid || output.txid === toHex(fromHex(txid).reverse());
}

/** The history row of the deposit of output, or a row from the output when the history has none. */
export function depositEntry(entries: ChainEntry[], output: DepositOutput): ChainEntry {
  return (
    entries.find((e) => sameDeposit(output, e.txid)) ?? {
      txid: output.txid,
      kind: 'deposit',
      sats: output.valueSats,
      feeSats: 0n,
      time: null,
      confirmations: null,
      confirmed: true,
      address: '',
      dropped: false,
      arriving: null,
    }
  );
}

/**
 * The L1 blocks left before the deposit txid can spend, 0 when it can. Null when the wallet holds no output of it and
 * the sidechain did not credit it.
 */
export function depositBlocksLeft(txid: string, outputs: DepositOutput[], l1Tip: number, credited: boolean): number | null {
  const output = outputs.find((o) => sameDeposit(o, txid));
  if (output) {
    return blocksLeft(output, l1Tip);
  }
  return credited ? 0 : null;
}

/** The last step of the history of a deposit: maturing with the blocks left, or matured. */
export function maturityStep(blocks: number): ReceiptStep {
  return blocks > 0
    ? { title: 'Maturing', detail: `${blocks} blocks left`, state: 'waiting' }
    : { title: 'Matured', detail: 'Ready to spend', state: 'done' };
}
