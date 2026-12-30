/** The dust output a BIP47 notification pays to the recipient. */
export const bip47NotificationDustSats = 546n;

/** What a previewed send takes from the wallet. A first BIP47 payment also pays its notification fee and dust. */
export function sendTotals(input: {
  amountSats: bigint;
  feeSats: bigint | null;
  notificationFeeSats: bigint;
  feeAdded: boolean;
  spendableSats: bigint | null;
}): { notificationSats: bigint; youSend: bigint; balanceAfter: bigint | null } {
  const notificationSats = input.notificationFeeSats > 0n ? input.notificationFeeSats + bip47NotificationDustSats : 0n;
  const youSend = input.amountSats + (input.feeAdded && input.feeSats !== null ? input.feeSats : 0n) + notificationSats;
  const balanceAfter = input.spendableSats !== null && input.feeSats !== null ? input.spendableSats - youSend : null;
  return { notificationSats, youSend, balanceAfter };
}

/** What MAX keeps back for the BIP47 notification, from a probe send of dust: the whole notification coin, or an estimate of fee and dust. */
export function notificationKeepBack(probe: {
  feeIsEstimate: boolean;
  notificationFeeSats: bigint;
  notificationInput?: { amountSats: bigint };
}): bigint {
  if (probe.feeIsEstimate) {
    return probe.notificationFeeSats > 0n ? probe.notificationFeeSats + bip47NotificationDustSats : 0n;
  }
  return probe.notificationInput?.amountSats ?? 0n;
}

/** The fee targets of the Fee panel, in blocks. */
export const sendFeeTargets = [1, 3, 6] as const;

/** The name of a fee target in blocks. Null is a fee rate the user typed. */
export function sendFeeTargetLabel(target: number | null): string {
  return target === null ? 'Custom' : target === 1 ? 'Next Block' : `${target} Blocks`;
}

/** A fee rate such as "2 sat/vB", with one decimal only when the rate has one. */
export function feeRateLabel(rate: number, subunitSingular: string): string {
  return `${Number.isInteger(rate) ? rate.toFixed(0) : rate.toFixed(1)} ${subunitSingular}/vB`;
}

/** What the Fee row shows while the fee is unknown: the target and its rate. */
export function feeChoiceLabel(target: number | null, rate: number | null, subunitSingular: string): string {
  if (target === null || rate === null) {
    return sendFeeTargetLabel(target);
  }
  return `${sendFeeTargetLabel(target)} · ${feeRateLabel(rate, subunitSingular)}`;
}
