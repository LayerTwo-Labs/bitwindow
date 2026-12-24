import { shortAddress } from '@/lib/format';
import { formatCount, type Json, list, num, obj, str } from '@/lib/truthcoin';

/** The miner fee rate of an opening, in sats per byte. */
export const channelFeeRate = 1;

export const damaged = 'The message is damaged. Ask for it again.';

/** Data that is no channel balance or state. */
export class FormatError extends Error {}

/** A message the wallet must not act on, with the reason. */
export class Refused extends Error {}

/** What one party owns inside a channel. */
export type ChannelBalance = { sats: number; shares: number[] };

const isCount = (value: unknown): value is number => typeof value === 'number' && Number.isInteger(value) && value >= 0;

export function parseBalance(raw: unknown): ChannelBalance {
  const json = obj(raw);
  if (!isCount(json.sats) || !Array.isArray(json.shares) || !json.shares.every(isCount)) {
    throw new FormatError('no channel balance');
  }
  return { sats: json.sats, shares: [...json.shares] };
}

export const balanceJson = (balance: ChannelBalance) => ({ sats: balance.sats, shares: balance.shares });

/** A numbered split of a channel. raw is the JSON the node signs. */
export type ChannelState = { raw: Json; channelId: string; number: number; isClose: boolean; balances: ChannelBalance[] };

function stateOf(raw: Json): ChannelState {
  return {
    raw,
    channelId: str(raw.channel_id),
    number: num(raw.number),
    isClose: raw.type === 'Close',
    balances: list(raw.balances).map(parseBalance),
  };
}

/** A state with two balances of one shape. Throws a FormatError for anything else. */
export function parseState(raw: unknown): ChannelState {
  const json = obj(raw);
  if (typeof json.channel_id !== 'string' || !Number.isInteger(json.number) || typeof json.type !== 'string') {
    throw new FormatError('no channel state');
  }
  if (!Array.isArray(json.balances) || json.balances.length !== 2) {
    throw new FormatError('no channel state');
  }
  const state = stateOf(json);
  if (state.balances[0].shares.length !== state.balances[1].shares.length) {
    throw new FormatError('no channel state');
  }
  return state;
}

export function sameBalances(a: ChannelState, b: ChannelState): boolean {
  return JSON.stringify(a.balances.map(balanceJson)) === JSON.stringify(b.balances.map(balanceJson));
}

export type ChannelStatus = 'opening' | 'unconfirmed' | 'open' | 'closing' | 'ended';

export const channelStatusNames: Record<ChannelStatus, string> = {
  opening: 'Waits for a signature',
  unconfirmed: 'Opening',
  open: 'Open',
  closing: 'Closing',
  ended: 'Ended',
};

/** One channel of this wallet, as channel_list_mine reports it. */
export type OwnChannel = {
  channelId: string;
  party: string;
  marketId: string | null;
  parties: string[];
  window: number;
  stepFeeSats: number;
  reserveSats: number;
  windowEnd: number | null;
  /** 0 or 1: the place of this wallet's party in every pair of balances. */
  myIndex: number;
  otherParty: string | null;
  /** The number and split of a posted state that waits out its window. */
  pendingNumber: number | null;
  pendingBalances: ChannelBalance[];
  postedByMe: boolean;
  restored: boolean;
  signedClose: boolean;
  hasEvidence: boolean;
  /** The states this party signed, lowest first. */
  signed: ChannelState[];
  /** The highest update the other party signed, which this party may post alone. */
  postable: Json | null;
  /** The split that a close alone pays: the postable state, else the latest agreed split. */
  postableBalances: ChannelBalance[];
  /** The number of the latest state both parties signed. The opening is state 1. */
  stateNumber: number;
  /** The latest split both parties signed. */
  balances: ChannelBalance[];
  mine: ChannelBalance | null;
  theirs: ChannelBalance | null;
  status: ChannelStatus;
  /** A restored record neither signs nor posts. */
  canSign: boolean;
  /** The close of the latest agreed state, unsigned. */
  closeState: Json;
};

function parseOwnChannel(raw: Json, pendingOpen: boolean): OwnChannel {
  const channel = raw.channel ? obj(raw.channel) : null;
  const record = obj(raw.record);
  const agreed = raw.agreed ? stateOf(obj(raw.agreed)) : null;
  const parties = list(channel?.parties).map(str);
  const party = str(raw.party);
  const myIndex = parties.indexOf(party) === 1 ? 1 : 0;
  const pending = channel?.pending ? obj(channel.pending) : null;
  const held = list(record.held).map(obj);
  const updates = held.filter((s) => obj(s.state).type !== 'Close').sort((a, b) => num(obj(b.state).number) - num(obj(a.state).number));
  const balances = agreed ? agreed.balances : list(channel?.opening).map(parseBalance);
  const stateNumber = agreed?.number ?? 1;
  const status: ChannelStatus = pendingOpen
    ? 'opening'
    : record.gone_height !== undefined && record.gone_height !== null
      ? 'ended'
      : channel === null
        ? 'unconfirmed'
        : pending
          ? 'closing'
          : 'open';
  const restored = record.restored === true;
  const signedClose = record.signed_close === true;
  const channelId = str(raw.channel_id);
  return {
    channelId,
    party,
    marketId: channel?.market_id === undefined || channel?.market_id === null ? null : str(channel.market_id),
    parties,
    window: num(channel?.window),
    stepFeeSats: num(channel?.step_fee_sats),
    reserveSats: num(channel?.reserve_sats),
    windowEnd: typeof raw.window_end === 'number' ? raw.window_end : null,
    myIndex,
    otherParty: parties.length === 2 ? parties[1 - myIndex] : null,
    pendingNumber: pending && typeof pending.number === 'number' ? pending.number : null,
    pendingBalances: list(pending?.balances).map(parseBalance),
    postedByMe: pending !== null && (pending.poster === 'One' ? 1 : 0) === myIndex,
    restored,
    signedClose,
    hasEvidence: record.evidence !== undefined && record.evidence !== null,
    signed: list(record.signed)
      .map((s) => stateOf(obj(s)))
      .sort((a, b) => a.number - b.number),
    postable: updates[0] ?? null,
    postableBalances: updates[0] ? stateOf(obj(updates[0].state)).balances : balances,
    stateNumber,
    balances,
    mine: balances.length === 2 ? balances[myIndex] : null,
    theirs: balances.length === 2 ? balances[1 - myIndex] : null,
    status,
    canSign: status === 'open' && !restored && !signedClose,
    closeState: { channel_id: channelId, number: stateNumber, type: 'Close', balances: balances.map(balanceJson) },
  };
}

export function parseChannels(json: string): OwnChannel[] {
  const result = obj(json ? JSON.parse(json) : {});
  const waiting = new Set(list(result.pending_opens).map(str));
  return list(result.channels)
    .map(obj)
    .map((c) => parseOwnChannel(c, waiting.has(str(c.channel_id))));
}

/** A balance in words: "12,000 sats · 400 Yes". labels names each share slot. */
export function describeBalance(balance: ChannelBalance, labels: string[]): string {
  return [
    `${formatCount(balance.sats)} sats`,
    ...balance.shares.flatMap((shares, i) => (shares > 0 ? [`${formatCount(shares)} ${labels[i] ?? 'shares'}`] : [])),
  ].join(' · ');
}

/** What each party puts in, what this wallet pays, and the fee rate. opening holds this wallet first. */
export function openingRows(opening: ChannelBalance[], labels: string[]): [string, string][] {
  return [
    ['You put in', describeBalance(opening[0], labels)],
    ['They put in', describeBalance(opening[1], labels)],
    ['This wallet pays', `${formatCount(opening[0].sats + opening[1].sats)} sats`],
    ['Miner fee', `${channelFeeRate} sat per byte`],
  ];
}

export type ChannelMessageKind = 'open' | 'openSigned' | 'propose' | 'accept' | 'finish' | 'close';

const kinds: ChannelMessageKind[] = ['open', 'openSigned', 'propose', 'accept', 'finish', 'close'];

/** What two parties of a channel copy to each other. */
export type ChannelMessage = { kind: ChannelMessageKind; channelId: string; body: Json };

const tag = 'truthcoin_channel';

export function encodeMessage(message: ChannelMessage): string {
  return JSON.stringify({ [tag]: 1, kind: message.kind, channel_id: message.channelId, ...message.body });
}

/** Null when the text is no channel message. */
export function decodeMessage(text: string): ChannelMessage | null {
  let json: unknown;
  try {
    json = JSON.parse(text.trim());
  } catch {
    return null;
  }
  const body = obj(json);
  if (body[tag] !== 1) {
    return null;
  }
  const kind = kinds.find((k) => k === body.kind);
  if (!kind || typeof body.channel_id !== 'string') {
    return null;
  }
  return { kind, channelId: body.channel_id, body };
}

export function messageMap(message: ChannelMessage, key: string): Json | null {
  const value = message.body[key];
  return value && typeof value === 'object' && !Array.isArray(value) ? (value as Json) : null;
}

/** An opening that waits for the signature of the other party. opening holds this wallet first. */
export type OpenedChannel = { message: ChannelMessage; marketId: string; opening: ChannelBalance[] };

/** What a pasted message asks for, in words, before the wallet signs anything. */
export type MessageReview = { title: string; rows: [string, string][]; action: string; warning: string | null };

export type ReviewContext = {
  channels: OwnChannel[];
  addresses: string[];
  addressesKnown: boolean;
  openings: Map<string, OpenedChannel>;
  labels: (channel: OwnChannel) => string[];
  marketTitle: (channel: OwnChannel) => string;
  marketName: (marketId: string) => string;
  marketLabels: (marketId: string) => string[];
};

export function channelOf(message: ChannelMessage, channels: OwnChannel[]): OwnChannel {
  const channel = channels.find((c) => c.channelId === message.channelId);
  if (!channel) {
    throw new Refused('This wallet has no record of that channel.');
  }
  return channel;
}

/** The state under key, or under key.state when it is signed. */
export function messageState(message: ChannelMessage, key: string, signed = true): ChannelState {
  const value = messageMap(message, key);
  const state = parseState(signed ? value?.state : value);
  if (state.channelId !== message.channelId) {
    throw new Refused(damaged);
  }
  return state;
}

function split(channel: OwnChannel, state: ChannelState): ChannelBalance[] {
  const slots = channel.balances[0]?.shares.length;
  if (state.balances.some((b) => b.shares.length !== slots)) {
    throw new Refused(damaged);
  }
  return state.balances;
}

function tradeRows(channel: OwnChannel, next: ChannelState, labels: string[]): [string, string][] {
  const now = channel.mine ?? { sats: 0, shares: [] };
  const then = split(channel, next)[channel.myIndex];
  const signed = (delta: number, unit: string) => `${delta > 0 ? '+' : '−'}${formatCount(Math.abs(delta))} ${unit}`;
  return [
    ...then.shares.flatMap((shares, i): [string, string][] =>
      i < now.shares.length && shares !== now.shares[i] ? [[labels[i] ?? 'Shares', signed(shares - now.shares[i], 'shares')]] : [],
    ),
    ...(then.sats !== now.sats ? [['Sats', signed(then.sats - now.sats, 'sats')] as [string, string]] : []),
    ['You then hold', describeBalance(then, labels)],
  ];
}

function review(message: ChannelMessage, ctx: ReviewContext): MessageReview {
  switch (message.kind) {
    case 'open': {
      const party = message.body.party;
      const balance = messageMap(message, 'balance');
      if (typeof party !== 'string' || !balance || !messageMap(message, 'transaction')) {
        throw new Refused(damaged);
      }
      if (ctx.addressesKnown && !ctx.addresses.includes(party)) {
        throw new Refused('The opening names an address of another wallet.');
      }
      const put = parseBalance(balance);
      return {
        title: 'They ask you to join a channel',
        rows: [
          ['Your address', shortAddress(party, 8, 4)],
          ['You put in', `${formatCount(put.sats)} sats · shares ${put.shares.join(' / ')}`],
        ],
        action: 'Sign the opening',
        warning: 'Your shares move into the channel when it opens.',
      };
    }
    case 'openSigned': {
      if (message.body.authorization === undefined || message.body.authorization === null) {
        throw new Refused(damaged);
      }
      const opened = ctx.openings.get(message.channelId);
      if (!opened) {
        throw new Refused('The app does not know the amounts of this opening. Forget it and open it again.');
      }
      return {
        title: 'They signed the opening',
        rows: [['Market', ctx.marketName(opened.marketId)], ...openingRows(opened.opening, ctx.marketLabels(opened.marketId))],
        action: 'Open the channel',
        warning: null,
      };
    }
    case 'propose': {
      const channel = channelOf(message, ctx.channels);
      if (!channel.canSign) {
        throw new Refused('This channel cannot trade now.');
      }
      const update = messageState(message, 'update');
      const lockIn = messageState(message, 'lock_in', false);
      if (update.isClose || lockIn.isClose || update.number !== channel.stateNumber + 1) {
        throw new Refused('The offer does not follow the latest state of the channel.');
      }
      if (lockIn.number !== update.number + 1 || !sameBalances(lockIn, update)) {
        throw new Refused('The two halves of the offer do not match.');
      }
      return {
        title: 'They offer a trade',
        rows: [['Market', ctx.marketTitle(channel)], ...tradeRows(channel, update, ctx.labels(channel))],
        action: 'Accept the trade',
        warning: null,
      };
    }
    case 'accept': {
      const channel = channelOf(message, ctx.channels);
      const update = messageState(message, 'update');
      const lockIn = messageState(message, 'lock_in');
      const mine = channel.signed.find((s) => s.number === update.number);
      if (!mine || !sameBalances(mine, update)) {
        throw new Refused('This answers a trade you did not offer.');
      }
      if (lockIn.number !== update.number + 1 || !sameBalances(lockIn, update)) {
        throw new Refused('The answer changes the trade you offered. Do not sign it.');
      }
      return {
        title: 'They accepted your trade',
        rows: [['You then hold', describeBalance(split(channel, update)[channel.myIndex], ctx.labels(channel))]],
        action: 'Finish the trade',
        warning: null,
      };
    }
    case 'finish': {
      const channel = channelOf(message, ctx.channels);
      const lockIn = messageState(message, 'lock_in');
      return {
        title: 'They finished the trade',
        rows: [['You now hold', describeBalance(split(channel, lockIn)[channel.myIndex], ctx.labels(channel))]],
        action: 'Save it',
        warning: null,
      };
    }
    case 'close': {
      const channel = channelOf(message, ctx.channels);
      const close = messageState(message, 'state');
      if (!close.isClose) {
        throw new Refused('The message holds no close.');
      }
      const parts = split(channel, close);
      const labels = ctx.labels(channel);
      return {
        title: 'They ask to close the channel',
        rows: [
          ['You get', describeBalance(parts[channel.myIndex], labels)],
          ['They get', describeBalance(parts[1 - channel.myIndex], labels)],
        ],
        action: 'Close and pay out',
        warning: close.number < channel.stateNumber ? 'This close is older than your last trade.' : null,
      };
    }
  }
}

/** Reads pasted text: the message and what it asks for, or why the wallet refuses it. */
export function readMessage(
  text: string,
  ctx: ReviewContext,
): { message: ChannelMessage; review: MessageReview } | { error: string } | null {
  if (text.trim() === '') {
    return null;
  }
  const message = decodeMessage(text);
  if (!message) {
    return { error: 'This is no channel message.' };
  }
  try {
    return { message, review: review(message, ctx) };
  } catch (err) {
    if (err instanceof Refused) {
      return { error: err.message };
    }
    if (err instanceof FormatError) {
      return { error: damaged };
    }
    throw err;
  }
}
