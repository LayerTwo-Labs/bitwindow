import type { WalletBalance } from '@/lib/wallet/types';

/** The word of the notes for mempool funds: L1 says unconfirmed, a sidechain says pending. */
export type PendingWord = 'unconfirmed' | 'pending';

/** Every coin of b, also the ones that cannot be spent yet. */
export function totalSats(b: WalletBalance): bigint {
  return b.confirmedSats + b.pendingSats + b.maturingSats;
}

export function addBalances(list: readonly WalletBalance[]): WalletBalance {
  return list.reduce(
    (sum, b) => ({
      confirmedSats: sum.confirmedSats + b.confirmedSats,
      pendingSats: sum.pendingSats + b.pendingSats,
      maturingSats: sum.maturingSats + b.maturingSats,
    }),
    { confirmedSats: 0n, pendingSats: 0n, maturingSats: 0n },
  );
}

/** The grey lines under a total for the part that cannot be spent yet, such as "1 ECX maturing". */
export function balanceNotes(b: WalletBalance, coin: (sats: bigint) => string, pending: PendingWord): string[] {
  return [
    ...(b.pendingSats > 0n ? [`${coin(b.pendingSats)} ${pending}`] : []),
    ...(b.maturingSats > 0n ? [`${coin(b.maturingSats)} maturing`] : []),
  ];
}
