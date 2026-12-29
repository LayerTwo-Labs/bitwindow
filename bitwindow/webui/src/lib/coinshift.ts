import { create } from '@bufbuild/protobuf';
import { type Swap, SwapPaymentSchema, SwapReservationSchema, SwapState } from '@/gen/coinshift/v1/coinshift_pb';
import { groupThousands } from '@/lib/format';

export type SwapTab = 'buy' | 'sell';

export const swapTabs: readonly { id: SwapTab; label: string }[] = [
  { id: 'buy', label: 'Buy ECX' },
  { id: 'sell', label: 'Sell ECX' },
];

export function parseSwapTab(text: string | null): SwapTab {
  return text === 'sell' ? 'sell' : 'buy';
}

/** The swaps of the node with the tips that their heights count from. */
export interface SwapBook {
  swaps: Swap[];
  sidechainHeight: number;
  mainchainHeight: number;
  /** The Coinshift addresses of the wallet. */
  mine: ReadonlySet<string>;
  /** Ids of the swaps that the wallet reserved and that no block holds yet. */
  reserving: ReadonlySet<string>;
}

/** The sidechain blocks that a reservation of `network` lasts, as the node sets them. */
export function acceptWindow(network: string): number {
  if (network === 'regtest') {
    return 20;
  }
  return network === 'signet' ? 72 : 144;
}

/** Swap writes of this browser that the book may not show yet, by swap id. */
export interface LocalSwaps {
  /** The claimer and the sidechain height at the send of each accept. */
  accepts: ReadonlyMap<string, { claimerAddress: string; sentAt: number }>;
  /** The L1 txid and the claimer of each payment. */
  payments: ReadonlyMap<string, { txid: string; claimerAddress: string }>;
  /** The sidechain height at the send of each cancel. */
  cancels: ReadonlyMap<string, number>;
}

/** `book` with the local accepts, payments and cancels of `local` that no block holds yet. */
export function withLocal(book: SwapBook, local: LocalSwaps, window: number): SwapBook {
  const reserving = new Set<string>();
  const swaps = book.swaps.map((swap) => {
    const cancelAt = local.cancels.get(swap.id);
    if (cancelAt !== undefined && swap.state === SwapState.PENDING && book.sidechainHeight < cancelAt + window) {
      return { ...swap, state: SwapState.CANCELLED };
    }
    const paid = local.payments.get(swap.id);
    if (swap.payment === undefined && paid !== undefined) {
      return { ...swap, payment: create(SwapPaymentSchema, { ...paid, confirmations: 0 }) };
    }
    const sent = local.accepts.get(swap.id);
    const onChain = swap.reservation !== undefined && swap.reservation.acceptedAtHeight > (sent?.sentAt ?? 0);
    if (sent === undefined || swap.payment !== undefined || onChain || book.sidechainHeight >= sent.sentAt + window) {
      return swap;
    }
    reserving.add(swap.id);
    const reservation = create(SwapReservationSchema, {
      claimerAddress: sent.claimerAddress,
      acceptedAtHeight: sent.sentAt,
      expiresAtHeight: sent.sentAt + window,
    });
    return { ...swap, reservation };
  });
  return { ...book, swaps, reserving };
}

/** The step of a reservation of the wallet in the Pay sheet. */
export type BuyPhase =
  | { kind: 'pay'; blocksLeft: number; deadline: number }
  /** Fewer blocks are left than the payment needs confirmations. */
  | { kind: 'tooLate'; blocksLeft: number; deadline: number }
  | { kind: 'lapsed'; deadline: number }
  | { kind: 'confirming'; confirmations: number; required: number; txid: string }
  | { kind: 'ready'; confirmations: number; required: number; txid: string }
  | { kind: 'final' };

/** The state of an offer of the wallet. */
export type SellPhase = 'open' | 'reserved' | 'paid' | 'completed' | 'closed';

export const sellStates: Record<SellPhase, string> = {
  open: 'Open',
  reserved: 'Reserved',
  paid: 'Paid',
  completed: 'Completed',
  closed: 'Closed',
};

/** The second line of a row of "Your offers", except an open offer. */
export const sellNotes: Record<Exclude<SellPhase, 'open'>, string> = {
  reserved: 'Reserved · Waits for the BTC payment',
  paid: 'Paid · Waits for the buyer to claim',
  completed: 'Completed · ECX claimed',
  closed: 'Closed · ECX returned to Available',
};

/** True while the swap waits for a payment and has not expired at the sidechain tip. */
export function swapOpen(swap: Swap, sidechainHeight: number): boolean {
  return swap.state === SwapState.PENDING && sidechainHeight < swap.expiresAtHeight;
}

export function reservationLive(swap: Swap, sidechainHeight: number): boolean {
  return swap.reservation !== undefined && sidechainHeight < swap.reservation.expiresAtHeight;
}

/** The address that can claim the swap: the live reservation, or else the commitment of the payment. */
function claimer(swap: Swap, sidechainHeight: number): string | undefined {
  if (swap.payment !== undefined) {
    return swap.payment.claimerAddress;
  }
  return reservationLive(swap, sidechainHeight) ? swap.reservation?.claimerAddress : undefined;
}

/** The mainchain height that a sidechain height maps to. A sidechain block needs a mainchain block, so it comes no sooner. */
export function mainchainBlock(book: Pick<SwapBook, 'sidechainHeight' | 'mainchainHeight'>, sidechainHeight: number): number {
  return book.mainchainHeight + Math.max(0, sidechainHeight - book.sidechainHeight);
}

export function blocksLeft(book: Pick<SwapBook, 'sidechainHeight'>, sidechainHeight: number): number {
  return Math.max(0, sidechainHeight - book.sidechainHeight);
}

/** The offers that the wallet can reserve, and its own open offers, cheapest price first. */
export function offers(book: SwapBook): Swap[] {
  return book.swaps
    .filter((s) => sellPhase(book, s) === 'open' && s.recipientAddress === '')
    .sort(comparePrice);
}

function comparePrice(a: Swap, b: Swap): number {
  const left = a.l1AmountSats * b.l2AmountSats;
  const right = b.l1AmountSats * a.l2AmountSats;
  return left < right ? -1 : left > right ? 1 : 0;
}

/** The swaps that another wallet made and this wallet reserved, paid or claimed. */
export function reservations(book: SwapBook): Swap[] {
  return book.swaps.filter((s) => {
    const c = s.payment?.claimerAddress ?? s.reservation?.claimerAddress;
    return c !== undefined && book.mine.has(c) && !book.mine.has(s.creatorAddress) && s.state !== SwapState.CANCELLED;
  });
}

export function ownOffers(book: SwapBook): Swap[] {
  return book.swaps.filter((s) => book.mine.has(s.creatorAddress));
}

export function buyPhase(book: Pick<SwapBook, 'sidechainHeight' | 'mainchainHeight'>, swap: Swap): BuyPhase {
  if (swap.state === SwapState.COMPLETED) {
    return { kind: 'final' };
  }
  const payment = swap.payment;
  if (payment !== undefined) {
    const required = swap.requiredConfirmations;
    const shown = { confirmations: Math.min(payment.confirmations, required), required, txid: payment.txid };
    return payment.confirmations >= required ? { kind: 'ready', ...shown } : { kind: 'confirming', ...shown };
  }
  const expires = Math.min(swap.reservation?.expiresAtHeight ?? 0, swap.expiresAtHeight);
  const deadline = mainchainBlock(book, expires);
  const left = blocksLeft(book, expires);
  if (left === 0 || swap.state !== SwapState.PENDING) {
    return { kind: 'lapsed', deadline };
  }
  if (left < swap.requiredConfirmations) {
    return { kind: 'tooLate', blocksLeft: left, deadline };
  }
  return { kind: 'pay', blocksLeft: left, deadline };
}

export function sellPhase(book: Pick<SwapBook, 'sidechainHeight'>, swap: Swap): SellPhase {
  if (swap.state === SwapState.COMPLETED) {
    return 'completed';
  }
  if (!swapOpen(swap, book.sidechainHeight)) {
    return 'closed';
  }
  if (swap.payment !== undefined) {
    return 'paid';
  }
  return claimer(swap, book.sidechainHeight) === undefined ? 'open' : 'reserved';
}

/** The second line of a row of "My Reservations". */
export function reservationNote(phase: BuyPhase): string {
  switch (phase.kind) {
    case 'pay':
    case 'tooLate':
    case 'lapsed':
      return `Pay by block ${groupThousands(phase.deadline)}`;
    case 'confirming':
      return 'Paid · Waits for BTC confirmations';
    case 'ready':
      return 'Confirmed · Prove to claim ECX';
    case 'final':
      return sellNotes.completed;
  }
}

const satsPerCoin = 100_000_000n;

/** "0.5000": the coin with 4 decimals, cut, not rounded. */
export function shortCoin(sats: bigint): string {
  const fraction = (sats % satsPerCoin).toString().padStart(8, '0').slice(0, 4);
  return `${sats / satsPerCoin}.${fraction}`;
}

/** "0.5000,0000". */
export function longCoin(sats: bigint): string {
  const fraction = (sats % satsPerCoin).toString().padStart(8, '0');
  return `${sats / satsPerCoin}.${fraction.slice(0, 4)},${fraction.slice(4)}`;
}

/** "0.5000 ECX for 0.0100 BTC". */
export function swapTitle(swap: Swap): string {
  return `${shortCoin(swap.l2AmountSats)} ECX for ${shortCoin(swap.l1AmountSats)} BTC`;
}

/** The BTC for one ECX, with 4 decimals. */
export function swapPrice(swap: Swap): string {
  if (swap.l2AmountSats === 0n) {
    return shortCoin(0n);
  }
  return shortCoin((swap.l1AmountSats * satsPerCoin) / swap.l2AmountSats);
}

/** "4c1e…9f30". */
export function shortHex(hex: string): string {
  return hex.length <= 8 ? hex : `${hex.slice(0, 4)}…${hex.slice(-4)}`;
}

/** The confirmations that an offer of `network` needs, as the node sets them. */
export function defaultConfirmations(network: string): number {
  return network === 'ecash' || network === 'main' || network === 'mainnet' ? 6 : 3;
}

/** The sidechain blocks until an offer of `network` expires, as the node sets them. */
export function swapLifetime(network: string): number {
  if (network === 'regtest') {
    return 50;
  }
  return network === 'signet' ? 432 : 1008;
}
