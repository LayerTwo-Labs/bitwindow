import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { type Bid, BidSchema, BidStatus } from '@/gen/web/v1/bmm_pb';
import {
  bidEntries,
  bidExplainer,
  bidFeeRate,
  bidHeroSubtitle,
  bidHeroTitle,
  bidRowStatus,
  bidRowTitle,
  bidsByTxid,
  bidsHeading,
  isShownBid,
  type ShownBid,
  txidBytes,
  txidHex,
  winningBid,
} from '@/lib/bmm';

function bid(first: number, status: BidStatus, feeSats: bigint, targetHeight: number | null = 1201): Bid {
  const txid = new Uint8Array(32);
  txid[0] = first;
  return create(BidSchema, {
    txid,
    slot: 9,
    status,
    feeSats,
    vsize: 200,
    targetHeight: targetHeight ?? undefined,
    sidechainBlockHash: new Uint8Array(32),
  });
}

function shown(b: Bid): ShownBid {
  if (!isShownBid(b)) {
    throw new Error('not a shown bid');
  }
  return b;
}

const coin = (sats: bigint) => `${sats} sats`;

describe('bid txids', () => {
  it('turns internal byte order into explorer hex and back', () => {
    const bytes = new Uint8Array(32);
    bytes[0] = 0xab;
    const hex = txidHex(bytes);
    expect(hex).toBe(`${'00'.repeat(31)}ab`);
    expect(txidBytes(hex)).toEqual(bytes);
  });

  it('keys the bids that have a status and a block by explorer txid', () => {
    const map = bidsByTxid([
      bid(1, BidStatus.WAITING, 100n),
      bid(2, BidStatus.LOST, 100n, null),
      bid(3, BidStatus.UNSPECIFIED, 100n),
    ]);
    expect([...map.keys()]).toEqual([`${'00'.repeat(31)}01`]);
  });
});

describe('bid rows', () => {
  it('names the sidechain', () => {
    expect(bidRowTitle('Thunder')).toBe('Block bid · Thunder');
  });

  it('shows the fee rate in sat/vB', () => {
    expect(bidFeeRate(bid(1, BidStatus.WAITING, 3000n))).toBe('15 sat/vB');
    expect(bidFeeRate(bid(1, BidStatus.WAITING, 300n))).toBe('1.5 sat/vB');
  });

  it('shows next for a waiting bid, the lost block for a lost bid, and nothing for a won bid', () => {
    expect(bidRowStatus(shown(bid(1, BidStatus.WAITING, 1n)))).toBe('For next block');
    expect(bidRowStatus(shown(bid(1, BidStatus.LOST, 1n, 12345)))).toBe('Lost block 12 345');
    expect(bidRowStatus(shown(bid(1, BidStatus.WON, 1n)))).toBeNull();
  });
});

describe('bid sheet', () => {
  it('has a hero for each status', () => {
    expect(bidHeroTitle(shown(bid(1, BidStatus.WON, 1n)), 'Thunder')).toBe('Thunder · Won');
    expect(bidHeroTitle(shown(bid(1, BidStatus.WAITING, 1n)), 'Thunder')).toBe('Thunder · Waiting');
    expect(bidHeroTitle(shown(bid(1, BidStatus.LOST, 1n)), 'Thunder')).toBe('Thunder · Lost');
    expect(bidHeroSubtitle(shown(bid(1, BidStatus.LOST, 1n, 1201)))).toBe('Bid for block 1 201');
    expect(bidsHeading(shown(bid(1, BidStatus.LOST, 1n, 1201)), 'Thunder')).toBe('Thunder bids for block 1 201');
  });

  it('explains a lost bid with the winning fee', () => {
    const lost = shown(bid(1, BidStatus.LOST, 300n));
    const won = bid(2, BidStatus.WON, 500n);
    expect(bidExplainer(lost, 'Thunder', won, coin)).toBe(
      'Each main-chain block includes at most one Thunder block. This bid offered 300 sats for block 1\u00a0201, but another won with 500 sats.\n\nLosing bids never confirm, so no fee is paid and the coins stay with the miner. The network drops them after about two weeks.',
    );
    expect(bidExplainer(lost, 'Thunder', undefined, coin)).toBeNull();
  });

  it('explains a waiting and a won bid', () => {
    expect(bidExplainer(shown(bid(1, BidStatus.WAITING, 1n)), 'Thunder', undefined, coin)).toMatch(/^This bid pays main-chain miners/);
    expect(bidExplainer(shown(bid(1, BidStatus.WON, 1n)), 'Thunder', undefined, coin)).toMatch(/^Main-chain miners picked this bid/);
  });

  it('lists the winner, then this bid, then the others faded', () => {
    const won = bid(2, BidStatus.WON, 500n);
    const lost = shown(bid(1, BidStatus.LOST, 300n));
    const other = bid(3, BidStatus.LOST, 400n);
    const entries = bidEntries([won, other, lost], lost);
    expect(entries.map((e) => [e.bid.txid[0], e.label, e.status, e.faded, e.current])).toEqual([
      [2, 'Winning bid', 'In block', false, false],
      [1, 'This bid', 'Did not win', false, true],
      [3, 'Other bid', 'Did not win', true, false],
    ]);
    expect(winningBid([lost, won])?.txid[0]).toBe(2);
  });

  it('lists a won bid one time, as the winner', () => {
    const won = shown(bid(2, BidStatus.WON, 500n));
    const entries = bidEntries([won, bid(1, BidStatus.LOST, 300n)], won);
    expect(entries.map((e) => [e.label, e.current])).toEqual([
      ['Winning bid', true],
      ['Other bid', false],
    ]);
  });

  it('takes the newest state of the opened bid from the list', () => {
    const opened = shown(bid(1, BidStatus.WAITING, 300n));
    const entries = bidEntries([bid(1, BidStatus.WON, 300n), bid(3, BidStatus.WAITING, 100n)], opened);
    expect(entries.map((e) => [e.label, e.status])).toEqual([
      ['Winning bid', 'In block'],
      ['Other bid', 'Waiting'],
    ]);
  });
});
