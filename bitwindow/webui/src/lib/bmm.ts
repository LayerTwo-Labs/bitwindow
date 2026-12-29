import { type Bid, BidStatus } from '@/gen/web/v1/bmm_pb';
import { groupThousands } from '@/lib/format';
import { feeRateText } from '@/lib/overview';
import { fromHex, toHex } from '@/lib/wallet/bytes';

export const bmmCopy = {
  rowLabel: 'Block bid',
  rowStatusNext: 'For next block',
  rowStatusLost: 'Lost block {block}',
  sheetTitle: 'Block bid',
  heroWon: 'Won',
  heroWaiting: 'Waiting',
  heroLost: 'Lost',
  heroSubtitle: 'Bid for block {block}',
  explainerHeading: 'How sidechain bids work',
  bodyLost:
    'Each main-chain block includes at most one {sidechain} block. This bid offered {fee} for block {block}, but another won with {winningFee}.\n\nLosing bids never confirm, so no fee is paid and the coins stay with the miner. The network drops them after about two weeks.',
  bodyWaiting:
    'This bid pays main-chain miners to include a sidechain block in the next block. Only one bid per sidechain wins, usually the highest fee. Losing bids never confirm and pay no fee.',
  bodyWon:
    'Main-chain miners picked this bid and included its sidechain block in the main chain. Its fee paid the miner, and rival bids for this block can never confirm.',
  bidsHeading: '{sidechain} bids for block {block}',
  labelWinner: 'Winning bid',
  labelThis: 'This bid',
  labelOther: 'Other bid',
  statusInBlock: 'In block',
  statusLost: 'Did not win',
  statusWaiting: 'Waiting',
  detailSidechain: 'Sidechain',
  detailSidechainBlock: 'Sidechain block',
  detailFeeRate: 'Fee rate',
  detailFirstSeen: 'First seen',
  detailTxid: 'Transaction ID',
} as const;

function fill(text: string, values: Record<string, string>): string {
  return text.replace(/\{(\w+)\}/g, (_, key: string) => values[key]);
}

export type KnownStatus = BidStatus.WAITING | BidStatus.WON | BidStatus.LOST;

/** A bid with a known status and the height of its block: the bids that the app shows. */
export type ShownBid = Bid & { status: KnownStatus; targetHeight: number };

export function isShownBid(bid: Bid): bid is ShownBid {
  return bid.status !== BidStatus.UNSPECIFIED && bid.targetHeight !== undefined;
}

/** The hex of an RPC txid in internal byte order, as the explorer shows it. */
export function txidHex(txid: Uint8Array): string {
  return toHex(txid.slice().reverse());
}

/** The RPC bytes, in internal byte order, of a txid in explorer hex. */
export function txidBytes(hex: string): Uint8Array {
  return fromHex(hex).reverse();
}

/** The shown bids by explorer txid. */
export function bidsByTxid(bids: readonly Bid[]): Map<string, ShownBid> {
  return new Map(bids.filter(isShownBid).map((bid) => [txidHex(bid.txid), bid]));
}

export function bidFeeRate(bid: Bid): string {
  return feeRateText(bid.feeSats, bid.vsize);
}

export function bidRowTitle(sidechain: string): string {
  return `${bmmCopy.rowLabel} · ${sidechain}`;
}

/** The status under the fee rate of a bid row. Null for a won bid, which shows its block as other rows do. */
export function bidRowStatus(bid: ShownBid): string | null {
  switch (bid.status) {
    case BidStatus.WAITING:
      return bmmCopy.rowStatusNext;
    case BidStatus.LOST:
      return fill(bmmCopy.rowStatusLost, { block: groupThousands(bid.targetHeight) });
    case BidStatus.WON:
      return null;
  }
}

const heroWords: Record<KnownStatus, string> = {
  [BidStatus.WAITING]: bmmCopy.heroWaiting,
  [BidStatus.WON]: bmmCopy.heroWon,
  [BidStatus.LOST]: bmmCopy.heroLost,
};

export function bidHeroTitle(bid: ShownBid, sidechain: string): string {
  return `${sidechain} · ${heroWords[bid.status]}`;
}

export function bidHeroSubtitle(bid: ShownBid): string {
  return fill(bmmCopy.heroSubtitle, { block: groupThousands(bid.targetHeight) });
}

export function bidsHeading(bid: ShownBid, sidechain: string): string {
  return fill(bmmCopy.bidsHeading, { sidechain, block: groupThousands(bid.targetHeight) });
}

/**
 * The body of the explainer. Null for a lost bid with no winning bid: the copy has no text for a block that took
 * no bid of the sidechain.
 */
export function bidExplainer(
  bid: ShownBid,
  sidechain: string,
  winner: Bid | undefined,
  coin: (sats: bigint) => string,
): string | null {
  switch (bid.status) {
    case BidStatus.WAITING:
      return bmmCopy.bodyWaiting;
    case BidStatus.WON:
      return bmmCopy.bodyWon;
    case BidStatus.LOST:
      return winner
        ? fill(bmmCopy.bodyLost, {
            sidechain,
            fee: coin(bid.feeSats),
            block: groupThousands(bid.targetHeight).replaceAll(' ', '\u00a0'),
            winningFee: coin(winner.feeSats),
          })
        : null;
  }
}

function sameTxid(a: Bid, b: Bid): boolean {
  return txidHex(a.txid) === txidHex(b.txid);
}

export type BidEntry = { bid: ShownBid; label: string; status: string; faded: boolean; current: boolean };

const entryStatuses: Record<KnownStatus, string> = {
  [BidStatus.WAITING]: bmmCopy.statusWaiting,
  [BidStatus.WON]: bmmCopy.statusInBlock,
  [BidStatus.LOST]: bmmCopy.statusLost,
};

/** The winning bid, then the opened bid, then the other bids in the order of the server. */
export function bidEntries(bids: readonly Bid[], opened: ShownBid): BidEntry[] {
  const shown = bids.filter(isShownBid);
  const current = shown.find((b) => sameTxid(b, opened)) ?? opened;
  const others = shown.filter((b) => !sameTxid(b, current));
  const winner = others.find((b) => b.status === BidStatus.WON);
  const entry = (bid: ShownBid, label: string, faded: boolean): BidEntry => ({
    bid,
    label,
    status: entryStatuses[bid.status],
    faded,
    current: sameTxid(bid, current),
  });
  return [
    ...(current.status === BidStatus.WON ? [entry(current, bmmCopy.labelWinner, false)] : []),
    ...(winner ? [entry(winner, bmmCopy.labelWinner, false)] : []),
    ...(current.status === BidStatus.WON ? [] : [entry(current, bmmCopy.labelThis, false)]),
    ...others.filter((b) => b !== winner).map((b) => entry(b, bmmCopy.labelOther, true)),
  ];
}

/** The winning bid among bids, if a block took one. */
export function winningBid(bids: readonly Bid[]): ShownBid | undefined {
  return bids.filter(isShownBid).find((b) => b.status === BidStatus.WON);
}
