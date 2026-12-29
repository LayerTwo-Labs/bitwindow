import { create, type MessageInitShape } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { type Swap, SwapSchema, SwapState } from '@/gen/coinshift/v1/coinshift_pb';
import {
  buyPhase,
  longCoin,
  mainchainBlock,
  offers,
  ownOffers,
  parseSwapTab,
  reservationNote,
  reservations,
  type SwapBook,
  sellPhase,
  shortCoin,
  shortHex,
  swapPrice,
  swapTitle,
  withLocal,
} from '@/lib/coinshift';

const me = 'MyAddress';
const maker = 'MakerAddress';

function swap(init: MessageInitShape<typeof SwapSchema> = {}) {
  return create(SwapSchema, {
    id: 'aa'.repeat(32),
    state: SwapState.PENDING,
    l1RecipientAddress: 'tb1qmaker',
    l1AmountSats: 1_000_000n,
    l2AmountSats: 50_000_000n,
    requiredConfirmations: 6,
    creatorAddress: maker,
    createdAtHeight: 90,
    expiresAtHeight: 500,
    ...init,
  });
}

function book(swaps: Swap[]): SwapBook {
  return { swaps, sidechainHeight: 100, mainchainHeight: 902_118, mine: new Set([me]), reserving: new Set() };
}

const reserved = (expiresAtHeight: number) => ({ claimerAddress: me, acceptedAtHeight: 90, expiresAtHeight });

describe('coinshift amounts', () => {
  it('cuts to 4 decimals in rows and keeps 8 in sheets', () => {
    expect(shortCoin(50_000_000n)).toBe('0.5000');
    expect(shortCoin(1_234_567_89n)).toBe('1.2345');
    expect(longCoin(1_000n)).toBe('0.0000,1000');
  });

  it('writes the title and the price per ECX', () => {
    expect(swapTitle(swap())).toBe('0.5000 ECX for 0.0100 BTC');
    expect(swapPrice(swap())).toBe('0.0200');
    expect(swapPrice(swap({ l2AmountSats: 0n }))).toBe('0.0000');
  });

  it('shortens a swap id', () => {
    expect(shortHex('4c1e00009f30')).toBe('4c1e…9f30');
  });

  it('reads the tab', () => {
    expect(parseSwapTab('sell')).toBe('sell');
    expect(parseSwapTab(null)).toBe('buy');
  });
});

describe('coinshift heights', () => {
  it('maps a sidechain height to a mainchain block', () => {
    expect(mainchainBlock(book([]), 162)).toBe(902_180);
    expect(mainchainBlock(book([]), 50)).toBe(902_118);
  });
});

describe('buyPhase', () => {
  it('asks for the payment while the reservation is live', () => {
    expect(buyPhase(book([]), swap({ reservation: reserved(162) }))).toEqual({ kind: 'pay', blocksLeft: 62, deadline: 902_180 });
  });

  it('stops the payment when fewer blocks are left than confirmations', () => {
    expect(buyPhase(book([]), swap({ reservation: reserved(104) })).kind).toBe('tooLate');
  });

  it('takes the swap expiry when it comes first', () => {
    expect(buyPhase(book([]), swap({ reservation: reserved(162), expiresAtHeight: 120 }))).toEqual({
      kind: 'pay',
      blocksLeft: 20,
      deadline: 902_138,
    });
  });

  it('shows a lapsed reservation', () => {
    expect(buyPhase(book([]), swap({ reservation: reserved(100) }))).toEqual({ kind: 'lapsed', deadline: 902_118 });
  });

  it('counts the confirmations of the payment', () => {
    const payment = { txid: 'ff', claimerAddress: me, confirmations: 2 };
    expect(buyPhase(book([]), swap({ reservation: reserved(162), payment }))).toEqual({
      kind: 'confirming',
      confirmations: 2,
      required: 6,
      txid: 'ff',
    });
    expect(buyPhase(book([]), swap({ payment: { ...payment, confirmations: 9 } }))).toEqual({
      kind: 'ready',
      confirmations: 6,
      required: 6,
      txid: 'ff',
    });
  });

  it('is final after the claim', () => {
    expect(buyPhase(book([]), swap({ state: SwapState.COMPLETED })).kind).toBe('final');
  });
});

describe('sellPhase', () => {
  it('follows the swap from open to closed', () => {
    const b = book([]);
    expect(sellPhase(b, swap())).toBe('open');
    expect(sellPhase(b, swap({ reservation: reserved(162) }))).toBe('reserved');
    expect(sellPhase(b, swap({ reservation: reserved(99) }))).toBe('open');
    expect(sellPhase(b, swap({ payment: { txid: 'ff', claimerAddress: me, confirmations: 0 } }))).toBe('paid');
    expect(sellPhase(b, swap({ state: SwapState.COMPLETED }))).toBe('completed');
    expect(sellPhase(b, swap({ state: SwapState.CANCELLED }))).toBe('closed');
    expect(sellPhase(b, swap({ expiresAtHeight: 100 }))).toBe('closed');
  });
});

describe('swap lists', () => {
  const open = swap({ id: '01', l1AmountSats: 2_100_000n, l2AmountSats: 100_000_000n });
  const cheap = swap({ id: '02', l1AmountSats: 570_000n, l2AmountSats: 30_000_000n, creatorAddress: me });
  const taken = swap({ id: '03', reservation: { ...reserved(162), claimerAddress: 'Other' } });
  const mineReserved = swap({ id: '04', reservation: reserved(162) });
  const fixed = swap({ id: '05', recipientAddress: 'Other' });

  it('lists the open offers, cheapest first', () => {
    expect(offers(book([open, cheap, taken, mineReserved, fixed])).map((s) => s.id)).toEqual(['02', '01']);
  });

  it('lists the reservations of the wallet', () => {
    expect(reservations(book([open, cheap, taken, mineReserved])).map((s) => s.id)).toEqual(['04']);
  });

  it('lists the offers of the wallet', () => {
    expect(ownOffers(book([open, cheap, taken])).map((s) => s.id)).toEqual(['02']);
  });

  it('writes the second line of a reservation', () => {
    expect(reservationNote({ kind: 'pay', blocksLeft: 62, deadline: 902_180 })).toBe('Pay by block 902 180');
    expect(reservationNote({ kind: 'ready', confirmations: 6, required: 6, txid: '' })).toBe('Confirmed · Prove to claim ECX');
  });
});

describe('withLocal', () => {
  const accepts = new Map([
    ['01', { claimerAddress: me, sentAt: 100 }],
    ['02', { claimerAddress: me, sentAt: 80 }],
  ]);

  it('reserves a sent accept until a block holds it or its window ends', () => {
    const open = swap({ id: '01' });
    const held = swap({ id: '02', reservation: reserved(162) });
    const out = withLocal(book([open, held]), { accepts, payments: new Map(), cancels: new Map() }, 72);
    expect([...out.reserving]).toEqual(['01']);
    expect(out.swaps[0].reservation).toMatchObject({ claimerAddress: me, expiresAtHeight: 172 });
    expect(out.swaps[1]).toBe(held);
    expect(withLocal({ ...book([open]), sidechainHeight: 172 }, { accepts, payments: new Map(), cancels: new Map() }, 72).reserving.size).toBe(0);
  });

  it('shows a sent payment before the book has it', () => {
    const payments = new Map([['01', { txid: 'ff', claimerAddress: me }]]);
    const out = withLocal(book([swap({ id: '01', reservation: reserved(162) })]), { accepts: new Map(), payments, cancels: new Map() }, 72);
    expect(buyPhase(out, out.swaps[0])).toMatchObject({ kind: 'confirming', confirmations: 0, txid: 'ff' });
  });

  it('closes a sent cancel until a block holds it or its window ends', () => {
    const cancels = new Map([['01', 100]]);
    const local = { accepts: new Map(), payments: new Map(), cancels };
    const out = withLocal(book([swap({ id: '01' })]), local, 72);
    expect(sellPhase(out, out.swaps[0])).toBe('closed');
    const later = withLocal({ ...book([swap({ id: '01' })]), sidechainHeight: 172 }, local, 72);
    expect(sellPhase(later, later.swaps[0])).toBe('open');
  });
});
