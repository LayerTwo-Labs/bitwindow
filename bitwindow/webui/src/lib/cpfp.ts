import type { PreviewBumpFeeResponse, WalletMetadata } from '@/gen/walletmanager/v1/walletmanager_pb';
import type { L1Tx } from '@/lib/l1';

/** True when the wallet holds the keys to sign a transaction alone. */
export function signsAlone(wallet: WalletMetadata | undefined): boolean {
  if (!wallet) {
    return true;
  }
  if (!wallet.multisig) {
    return !wallet.watchOnly;
  }
  return wallet.multisig.cosigners.filter((c) => c.held).length >= wallet.multisig.m;
}

/** An unconfirmed payment to a wallet that signs alone can pay for its own confirmation with a child. */
export function canAccelerate(tx: L1Tx, walletSigns: boolean): boolean {
  return walletSigns && tx.confirmations === 0 && !tx.abandoned && !tx.notInMempool && tx.netSats > 0n;
}

/** The rate typed in a fee field. An empty field gives no rate and no error: the backend then picks its own rate. */
export function typedFeeRate(text: string, unit: string): { rate: number | null; error: string | null } {
  const trimmed = text.trim();
  if (!trimmed) {
    return { rate: null, error: null };
  }
  const rate = /^[+-]?\d+$/.test(trimmed) ? Number(trimmed) : Number.NaN;
  if (!Number.isSafeInteger(rate) || rate <= 0) {
    return { rate: null, error: `Type a fee rate of 1 ${unit} or more.` };
  }
  return { rate, error: null };
}

/** A reason from the backend as a sentence: a capital first letter and a period at the end. */
export function reasonSentence(reason: string): string {
  const text = reason.trim();
  if (!text) {
    return '';
  }
  const capital = text[0].toUpperCase() + text.slice(1);
  return capital.endsWith('.') ? capital : `${capital}.`;
}

export const estimateTargets = [
  { target: 1, label: 'Fast · 1 block' },
  { target: 3, label: 'Medium · 3 blocks' },
  { target: 6, label: 'Slow · 6 blocks' },
];

/** The error a fee dialog shows when the backend gives no rate for a target. */
export function noEstimateText(target: number): string {
  return `No fee estimate for ${target} blocks. Type a rate instead.`;
}

export function estimateFailedText(target: number, error: string): string {
  return `Could not estimate the fee for ${target} blocks: ${error}`;
}

/** Time a rate must stay the same before a fee dialog shows a failed preview, in ms. */
export const feePreviewErrorDelay = 400;

/** What the bump-fee flow offers for one preview, and the line it shows when no replacement is possible. */
export type BumpFeeChoices = { showReplace: boolean; showAccelerate: boolean; reason: string };

export function bumpFeeChoices(preview: PreviewBumpFeeResponse): BumpFeeChoices {
  const ownsAnOutput = preview.outputs.some((o) => o.isMine);
  const hasChange = preview.outputs.some((o) => o.isChange);
  // A second child cannot spend an output a child of this wallet already took.
  const ownsUnspentOutput = preview.outputs.some((o) => o.isMine && !o.spent);
  const showAccelerate =
    preview.childReason === '' && !preview.notInMempool && ownsUnspentOutput && (!preview.canReplace || !hasChange);
  return {
    showReplace: preview.canReplace,
    showAccelerate,
    reason: bumpFeeReason(preview, ownsAnOutput, showAccelerate),
  };
}

function bumpFeeReason(preview: PreviewBumpFeeResponse, ownsAnOutput: boolean, showAccelerate: boolean): string {
  if (!preview.reason) {
    return '';
  }
  const reason = reasonSentence(preview.reason);
  if (preview.hasChild && preview.outputs.some((o) => o.isMine && o.spent)) {
    return `${reason} Bump the fee of that transaction instead.`;
  }
  if (showAccelerate) {
    return `${reason} We suggest CPFP instead.`;
  }
  if (!preview.canReplace && preview.notInMempool) {
    return `${reason} The node dropped it from its mempool, so CPFP cannot speed it up either. Send it again first.`;
  }
  if (!preview.canReplace && ownsAnOutput && preview.childReason) {
    return `${reason} CPFP cannot speed it up either, because ${preview.childReason}.`;
  }
  if (!preview.canReplace && !ownsAnOutput) {
    return `${reason} This wallet owns no output of it, so CPFP cannot speed it up either.`;
  }
  return reason;
}
