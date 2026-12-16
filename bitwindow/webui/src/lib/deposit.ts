/** Bytes of a deposit: two inputs, the sidechain output and change. */
export const depositTxVBytes = 10 + 2 * 148 + 2 * 34;

/** The fee of a deposit at a rate, in sats. */
export function depositFeeSats(satPerVByte: number): bigint {
  return BigInt(Math.ceil(satPerVByte * depositTxVBytes));
}
