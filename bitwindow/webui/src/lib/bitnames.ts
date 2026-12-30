import { type BitNameRegistration, BitNameRegistrationState } from '@/gen/web/v1/bitnames_pb';
import { paymentsPeer } from '@/lib/bitnames-chat';
import { publicChains, type WebSidechain } from '@/lib/mode';
import type { BitNamesActivity } from '@/lib/wallet-activity';

/** BitNames sidechain blocks before a reservation can register. */
export const minReservationAge = 1;

/** L1 blocks after the reservation of a name in which an older reservation can take it. */
export const maxReservationAge = 432;

/** L1 blocks in a day. */
const l1BlocksPerDay = 144;

/** BitNames blocks the browser waits after the reservation matures before it sends its own copy of the registration. */
export const fallbackGrace = 2;

/** A claim of the wallet, as the vault keeps it. Txids are hex in node order. */
export interface Claim {
  name: string;
  keyIndex: number;
  reservationTxid: string;
  registrationTxid: string;
  /** JSON of the signed registration, the copy the browser sends if the server does not. */
  registrationTx: Uint8Array;
  feeSats: bigint;
  /** Unix seconds. */
  reservedAt: number;
}

/** What the chain says about one name. Unset fields are unknown. */
export interface NameRecord {
  /** Hex of the 20 owner address bytes. */
  owner: string;
  registeredHeight: number;
  /** The prev main height of the block that holds the reservation of the owner. */
  reservationL1Height: number;
}

export interface Tips {
  bitnames: number;
  l1: number;
}

/** The state of a claim, in the order the user sees it. */
export type ClaimState =
  | { kind: 'confirming'; confirmations: 0 | 1 }
  | { kind: 'notFinal'; block: number; daysLeft: number }
  | { kind: 'final'; block: number }
  | { kind: 'lost' };

/**
 * The state of `claim` from the server registration and the chain record of its name. `owners` holds the hex address
 * bytes of the wallet.
 */
export function claimState(
  registration: BitNameRegistration | undefined,
  record: NameRecord | undefined,
  owners: ReadonlySet<string>,
  tips: Tips,
): ClaimState {
  if (registration?.state === BitNameRegistrationState.FAILED) {
    return { kind: 'lost' };
  }
  if (record !== undefined && !owners.has(record.owner)) {
    if (registration?.registrationHeight !== undefined) {
      return { kind: 'lost' };
    }
    return { kind: 'confirming', confirmations: registration?.reservationHeight === undefined ? 0 : 1 };
  }
  const block = registration?.registrationHeight ?? record?.registeredHeight;
  if (block === undefined || record === undefined) {
    return { kind: 'confirming', confirmations: registration?.reservationHeight === undefined ? 0 : 1 };
  }
  const finalAt = record.reservationL1Height + maxReservationAge + 1;
  if (tips.l1 >= finalAt) {
    return { kind: 'final', block };
  }
  return { kind: 'notFinal', block, daysLeft: Math.max(1, Math.ceil((finalAt - tips.l1) / l1BlocksPerDay)) };
}

/** True when the browser sends its own copy of the registration: the server lost it, or holds it past the grace. */
export function fallbackDue(registration: BitNameRegistration | undefined, tips: Tips): boolean {
  if (registration === undefined) {
    return false;
  }
  if (registration.registrationHeight !== undefined || registration.state === BitNameRegistrationState.FAILED) {
    return false;
  }
  const reserved = registration.reservationHeight;
  if (reserved === undefined) {
    return false;
  }
  const mature = tips.bitnames >= reserved + minReservationAge;
  if (registration.state === BitNameRegistrationState.UNKNOWN) {
    return mature;
  }
  return tips.bitnames >= reserved + minReservationAge + fallbackGrace;
}

/** What the find panel shows for a name. */
export type FindResult =
  | { kind: 'available' }
  | { kind: 'yours' }
  | { kind: 'confirming'; confirmations: 0 | 1 }
  | { kind: 'taken' };

/** The find result for a name with record `record` and the claim state of the wallet, if any. */
export function findResult(record: NameRecord | undefined, claim: ClaimState | undefined, owners: ReadonlySet<string>): FindResult {
  if (claim?.kind === 'confirming') {
    return claim;
  }
  if (record === undefined) {
    return { kind: 'available' };
  }
  return owners.has(record.owner) ? { kind: 'yours' } : { kind: 'taken' };
}

/** A card of the Getting started section on Home. */
export type GettingStartedCard = 'nickname' | 'deposit' | 'recovery';

export const gettingStartedCards: readonly GettingStartedCard[] = ['nickname', 'deposit', 'recovery'];

const closedKey = (card: GettingStartedCard) => `bitwindow.gettingStarted.closed.${card}`;

/** The local flags of the Getting started cards. */
export interface CardFlagStore {
  getItem(key: string): string | null;
  setItem(key: string, value: string): void;
}

export function closeGettingStartedCard(store: CardFlagStore, card: GettingStartedCard): void {
  store.setItem(closedKey(card), '1');
}

const cardChains: Record<GettingStartedCard, WebSidechain | null> = { nickname: 'bitnames', deposit: 'thunder', recovery: null };

/** The Getting started cards that Home shows: none when the user has a nickname, else the cards of chains that the user did not close. */
export function shownGettingStartedCards(
  store: CardFlagStore,
  hasNickname: boolean,
  chains: ReadonlySet<WebSidechain> = publicChains,
): GettingStartedCard[] {
  if (hasNickname) {
    return [];
  }
  return gettingStartedCards.filter((card) => {
    const chain = cardChains[card];
    return (chain === null || chains.has(chain)) && store.getItem(closedKey(card)) !== '1';
  });
}

/** A page of the BitNames chain. */
export type BitNamesView =
  | { kind: 'home'; find: boolean }
  | { kind: 'blocks' }
  | { kind: 'name'; nameHash: string }
  | { kind: 'claim'; nameHash: string }
  | { kind: 'messages'; peer: string | null };

const homePath = '/chain?name=bitnames';

export function bitnamesPath(view: BitNamesView): string {
  switch (view.kind) {
    case 'home':
      return view.find ? `${homePath}&find=1` : homePath;
    case 'blocks':
      return `${homePath}&tab=blocks`;
    case 'name':
      return `${homePath}&tab=name&hash=${view.nameHash}`;
    case 'claim':
      return `${homePath}&tab=claim&hash=${view.nameHash}`;
    case 'messages':
      return view.peer === null ? `${homePath}&tab=messages` : `${homePath}&tab=messages&peer=${encodeURIComponent(view.peer)}`;
  }
}

/** The BitNames page of the search parameters of /chain. A bad name hash gives Home. */
export function parseBitNamesView(params: { get(key: string): string | null }): BitNamesView {
  const tab = params.get('tab');
  const hash = params.get('hash') ?? '';
  if (tab === 'blocks') {
    return { kind: 'blocks' };
  }
  if (tab === 'name' && /^[0-9a-f]{64}$/.test(hash)) {
    return { kind: 'name', nameHash: hash };
  }
  if (tab === 'claim' && /^[0-9a-f]{64}$/.test(hash)) {
    return { kind: 'claim', nameHash: hash };
  }
  if (tab === 'messages') {
    const peer = params.get('peer');
    return { kind: 'messages', peer: peer === null || peer === '' ? null : peer };
  }
  return { kind: 'home', find: params.get('find') === '1' };
}

/** The BitNames page of an Activity row: the claim receipt, the name page or the chat. */
export function bitnamesActivityPath(a: BitNamesActivity): string {
  if (a.kind === 'message') {
    return bitnamesPath({ kind: 'messages', peer: a.peer });
  }
  if (a.kind === 'payment') {
    return bitnamesPath({ kind: 'messages', peer: paymentsPeer });
  }
  return bitnamesPath(a.state === 'confirming' || a.state === 'lost' ? { kind: 'claim', nameHash: a.nameHash } : { kind: 'name', nameHash: a.nameHash });
}

/** "Final in ~3 days" counts days with this word. */
export function daysText(days: number): string {
  return `${days} day${days === 1 ? '' : 's'}`;
}

/** The port of a data server when the domain names none. */
export const defaultDataPort = 6002;

/** `host:port` of a domain, with the default data port when it names none. */
export function hostWithPort(domain: string): string {
  const d = domain.trim();
  return d.includes(':') ? d : `${d}:${defaultDataPort}`;
}
