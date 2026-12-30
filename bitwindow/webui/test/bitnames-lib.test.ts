import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { BitNameRegistrationSchema, BitNameRegistrationState } from '@/gen/web/v1/bitnames_pb';
import {
  bitnamesPath,
  type CardFlagStore,
  claimState,
  closeGettingStartedCard,
  daysText,
  fallbackDue,
  findResult,
  hostWithPort,
  maxReservationAge,
  parseBitNamesView,
  shownGettingStartedCards,
} from '@/lib/bitnames';

const owners = new Set(['aa']);
const tips = { bitnames: 100, l1: 1000 };
const reg = (state: BitNameRegistrationState, reservationHeight?: number, registrationHeight?: number) =>
  create(BitNameRegistrationSchema, { state, reservationHeight, registrationHeight });

describe('claimState', () => {
  it('confirms in two steps', () => {
    expect(claimState(reg(BitNameRegistrationState.WAITING), undefined, owners, tips)).toEqual({ kind: 'confirming', confirmations: 0 });
    expect(claimState(reg(BitNameRegistrationState.WAITING, 99), undefined, owners, tips)).toEqual({
      kind: 'confirming',
      confirmations: 1,
    });
  });

  it('is not final until the reservation age passes, then final', () => {
    const record = { owner: 'aa', registeredHeight: 101, reservationL1Height: 900 };
    const r = reg(BitNameRegistrationState.BROADCAST, 99, 101);
    expect(claimState(r, record, owners, tips)).toEqual({ kind: 'notFinal', block: 101, daysLeft: 3 });
    expect(claimState(r, record, owners, { ...tips, l1: 900 + maxReservationAge })).toEqual({
      kind: 'notFinal',
      block: 101,
      daysLeft: 1,
    });
    expect(claimState(r, record, owners, { ...tips, l1: 900 + maxReservationAge + 1 })).toEqual({ kind: 'final', block: 101 });
  });

  it('counts the reservation age from the reservation, not from the registration block', () => {
    const record = { owner: 'aa', registeredHeight: 300, reservationL1Height: 700 };
    const r = reg(BitNameRegistrationState.BROADCAST, 99, 300);
    expect(claimState(r, record, owners, { ...tips, l1: 1000 })).toEqual({ kind: 'notFinal', block: 300, daysLeft: 1 });
    expect(claimState(r, record, owners, { ...tips, l1: 700 + maxReservationAge + 1 })).toEqual({ kind: 'final', block: 300 });
  });

  it('is lost when the server failed or another owner holds the name', () => {
    expect(claimState(reg(BitNameRegistrationState.FAILED, 99), undefined, owners, tips)).toEqual({ kind: 'lost' });
    const other = { owner: 'cd', registeredHeight: 101, reservationL1Height: 900 };
    expect(claimState(reg(BitNameRegistrationState.BROADCAST, 99, 101), other, owners, tips)).toEqual({ kind: 'lost' });
  });

  it('keeps an unregistered claim when another owner registers first', () => {
    const other = { owner: 'cd', registeredHeight: 101, reservationL1Height: 900 };
    expect(claimState(reg(BitNameRegistrationState.BROADCAST, 99), other, owners, tips)).toEqual({ kind: 'confirming', confirmations: 1 });
  });
});

describe('fallbackDue', () => {
  it('waits for the server for the grace blocks', () => {
    expect(fallbackDue(reg(BitNameRegistrationState.WAITING, 99), { ...tips, bitnames: 101 })).toBe(false);
    expect(fallbackDue(reg(BitNameRegistrationState.WAITING, 99), { ...tips, bitnames: 102 })).toBe(true);
  });

  it('sends at once when the server holds no registration', () => {
    expect(fallbackDue(reg(BitNameRegistrationState.UNKNOWN, 99), { ...tips, bitnames: 99 })).toBe(false);
    expect(fallbackDue(reg(BitNameRegistrationState.UNKNOWN, 99), { ...tips, bitnames: 100 })).toBe(true);
  });

  it('never sends a registered, failed or unreserved claim', () => {
    expect(fallbackDue(reg(BitNameRegistrationState.BROADCAST, 99, 100), tips)).toBe(false);
    expect(fallbackDue(reg(BitNameRegistrationState.FAILED, 99), tips)).toBe(false);
    expect(fallbackDue(reg(BitNameRegistrationState.WAITING), tips)).toBe(false);
    expect(fallbackDue(undefined, tips)).toBe(false);
  });
});

describe('findResult', () => {
  const record = (owner: string) => ({ owner, registeredHeight: 1, reservationL1Height: 1 });
  it('shows available, yours, taken and confirming', () => {
    expect(findResult(undefined, undefined, owners)).toEqual({ kind: 'available' });
    expect(findResult(record('aa'), undefined, owners)).toEqual({ kind: 'yours' });
    expect(findResult(record('cd'), undefined, owners)).toEqual({ kind: 'taken' });
    expect(findResult(undefined, { kind: 'confirming', confirmations: 1 }, owners)).toEqual({ kind: 'confirming', confirmations: 1 });
  });
});

function memoryStore(): CardFlagStore {
  const items = new Map<string, string>();
  return { getItem: (k) => items.get(k) ?? null, setItem: (k, v) => void items.set(k, v) };
}

describe('Getting started cards', () => {
  it('shows each card until the user closes it, and none with a nickname', () => {
    const store = memoryStore();
    expect(shownGettingStartedCards(store, false)).toEqual(['nickname', 'deposit', 'recovery']);
    expect(shownGettingStartedCards(store, true)).toEqual([]);
    closeGettingStartedCard(store, 'deposit');
    expect(shownGettingStartedCards(store, false)).toEqual(['nickname', 'recovery']);
    closeGettingStartedCard(store, 'nickname');
    closeGettingStartedCard(store, 'recovery');
    expect(shownGettingStartedCards(store, false)).toEqual([]);
  });

  it('leaves out the cards of a hidden chain', () => {
    const store = memoryStore();
    expect(shownGettingStartedCards(store, false, new Set(['thunder']))).toEqual(['deposit', 'recovery']);
    expect(shownGettingStartedCards(store, false, new Set())).toEqual(['recovery']);
  });
});

describe('BitNames paths', () => {
  it('round trips each view', () => {
    const hash = 'ab'.repeat(32);
    for (const view of [
      { kind: 'home', find: false },
      { kind: 'home', find: true },
      { kind: 'blocks' },
      { kind: 'name', nameHash: hash },
      { kind: 'claim', nameHash: hash },
      { kind: 'messages', peer: null },
      { kind: 'messages', peer: 'bob & co' },
    ] as const) {
      expect(parseBitNamesView(new URL(bitnamesPath(view), 'http://x').searchParams)).toEqual(view);
    }
  });

  it('gives Home for a bad hash', () => {
    expect(parseBitNamesView(new URLSearchParams('tab=name&hash=zz'))).toEqual({ kind: 'home', find: false });
  });

  it('adds the default data port to a bare domain', () => {
    expect(hostWithPort(' example.com ')).toBe('example.com:6002');
    expect(hostWithPort('example.com:80')).toBe('example.com:80');
  });

  it('counts days', () => {
    expect(daysText(1)).toBe('1 day');
    expect(daysText(3)).toBe('3 days');
  });
});
