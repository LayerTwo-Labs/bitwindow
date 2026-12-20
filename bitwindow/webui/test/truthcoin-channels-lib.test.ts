import { describe, expect, it } from 'vitest';
import {
  damaged,
  decodeMessage,
  encodeMessage,
  type OwnChannel,
  parseChannels,
  parseState,
  type ReviewContext,
  readMessage,
} from '@/lib/truthcoin-channels';

const state = (number: number, type = 'Update', mine = { sats: 900, shares: [0, 12] }) => ({
  channel_id: 'c1',
  number,
  type,
  balances: [mine, { sats: 500, shares: [5, 0] }],
});

const channelJson = (extra: Record<string, unknown> = {}) => ({
  channel_id: 'c1',
  party: 'tc1a',
  channel: {
    parties: ['tc1a', 'tc1b'],
    market_id: 'm1',
    window: 144,
    step_fee_sats: 5,
    reserve_sats: 100,
    opening: [
      { sats: 1000, shares: [0, 0] },
      { sats: 500, shares: [5, 10] },
    ],
  },
  agreed: state(3, 'Update', { sats: 1000, shares: [0, 10] }),
  record: { held: [{ state: state(3), authorization: 'z' }], signed: [state(4)] },
  ...extra,
});

const list = (channels: unknown[], pending: string[] = []) => parseChannels(JSON.stringify({ channels, pending_opens: pending }));

const ctx = (channels: OwnChannel[], addresses = ['tc1a']): ReviewContext => ({
  channels,
  addresses,
  addressesKnown: true,
  openings: new Map(),
  labels: () => ['No', 'Yes'],
  marketTitle: () => 'Rain',
  marketName: () => 'Rain',
  marketLabels: () => ['No', 'Yes'],
});

const message = (kind: string, body: Record<string, unknown>, channelId = 'c1') =>
  JSON.stringify({ truthcoin_channel: 1, kind, channel_id: channelId, ...body });

const errorOf = (text: string, channels = list([channelJson()]), addresses?: string[]) => {
  const read = readMessage(text, ctx(channels, addresses));
  return read && 'error' in read ? read.error : null;
};

describe('channel messages', () => {
  it('decodes what it encodes', () => {
    const text = encodeMessage({ kind: 'close', channelId: 'c1', body: { state: { a: 1 } } });
    expect(decodeMessage(text)).toEqual({
      kind: 'close',
      channelId: 'c1',
      body: { truthcoin_channel: 1, kind: 'close', channel_id: 'c1', state: { a: 1 } },
    });
  });

  it('decodes no other text', () => {
    expect(decodeMessage('hello')).toBeNull();
    expect(decodeMessage('{"kind":"close","channel_id":"c1"}')).toBeNull();
    expect(decodeMessage(message('pay', {}))).toBeNull();
    expect(errorOf('hello')).toBe('This is no channel message.');
    expect(readMessage('  ', ctx([]))).toBeNull();
  });
});

describe('parseChannels', () => {
  it('reads the status of each channel', () => {
    const [open, opening, unconfirmed, closing, ended] = list(
      [
        channelJson(),
        channelJson({ channel_id: 'c2' }),
        channelJson({ channel_id: 'c3', channel: null, agreed: null }),
        channelJson({ channel_id: 'c4', channel: { ...channelJson().channel, pending: { number: 2, poster: 'One', balances: [] } } }),
        channelJson({ channel_id: 'c5', record: { gone_height: 9 } }),
      ],
      ['c2'],
    );
    expect([open, opening, unconfirmed, closing, ended].map((c) => c.status)).toEqual(['open', 'opening', 'unconfirmed', 'closing', 'ended']);
    expect(closing.postedByMe).toBe(false);
    expect(open.canSign).toBe(true);
    expect(open.mine).toEqual({ sats: 1000, shares: [0, 10] });
    expect(open.otherParty).toBe('tc1b');
  });

  it('posts the highest held update, never a close', () => {
    const [c] = list([
      channelJson({
        record: {
          held: [
            { state: state(3), authorization: 'a' },
            { state: state(7, 'Close'), authorization: 'b' },
            { state: state(5, 'Update', { sats: 700, shares: [0, 9] }), authorization: 'c' },
          ],
        },
      }),
    ]);
    expect(c.postable).toEqual({ state: state(5, 'Update', { sats: 700, shares: [0, 9] }), authorization: 'c' });
    expect(c.postableBalances).toEqual(parseState(state(5, 'Update', { sats: 700, shares: [0, 9] })).balances);
    expect(c.postableBalances).not.toEqual(c.balances);
  });

  it('holds no state to post with no held update', () => {
    expect(list([channelJson({ record: {} })])[0].postable).toBeNull();
  });

  it('puts the wallet side first for the second party', () => {
    const [c] = list([channelJson({ party: 'tc1b' })]);
    expect(c.myIndex).toBe(1);
    expect(c.mine).toEqual({ sats: 500, shares: [5, 0] });
    expect(c.otherParty).toBe('tc1a');
  });
});

describe('readMessage refusals', () => {
  const update = (number: number, mine?: { sats: number; shares: number[] }) => ({ state: state(number, 'Update', mine), authorization: 'x' });

  it('reviews a good offer', () => {
    const read = readMessage(message('propose', { update: update(4), lock_in: state(5) }), ctx(list([channelJson()])));
    expect(read && 'review' in read && read.review.title).toBe('They offer a trade');
  });

  it('refuses an opening for another wallet', () => {
    const text = message('open', { party: 'tc1x', balance: { sats: 0, shares: [1] }, transaction: {} });
    expect(errorOf(text)).toBe('The opening names an address of another wallet.');
  });

  it('refuses a damaged opening', () => {
    expect(errorOf(message('open', { party: 'tc1a' }))).toBe(damaged);
  });

  it('refuses a signed opening it did not build', () => {
    expect(errorOf(message('openSigned', { authorization: 'x' }))).toBe(
      'The app does not know the amounts of this opening. Forget it and open it again.',
    );
  });

  it('refuses an unknown channel', () => {
    expect(errorOf(message('propose', { update: update(4), lock_in: state(5) }, 'c9'))).toBe('This wallet has no record of that channel.');
  });

  it('refuses a trade on a channel that cannot trade', () => {
    const channels = list([channelJson({ record: { restored: true } })]);
    expect(errorOf(message('propose', { update: update(4), lock_in: state(5) }), channels)).toBe('This channel cannot trade now.');
  });

  it('refuses an offer that skips a state', () => {
    expect(errorOf(message('propose', { update: update(6), lock_in: state(7) }))).toBe(
      'The offer does not follow the latest state of the channel.',
    );
  });

  it('refuses an offer whose halves differ', () => {
    expect(errorOf(message('propose', { update: update(4), lock_in: state(5, 'Update', { sats: 1, shares: [0, 12] }) }))).toBe(
      'The two halves of the offer do not match.',
    );
  });

  it('refuses an answer to a trade it did not offer', () => {
    expect(errorOf(message('accept', { update: update(4, { sats: 1, shares: [0, 12] }), lock_in: update(5) }))).toBe(
      'This answers a trade you did not offer.',
    );
  });

  it('refuses an answer that changes the trade', () => {
    expect(errorOf(message('accept', { update: update(4), lock_in: update(5, { sats: 1, shares: [0, 12] }) }))).toBe(
      'The answer changes the trade you offered. Do not sign it.',
    );
  });

  it('refuses a close message with no close', () => {
    expect(errorOf(message('close', { state: update(4) }))).toBe('The message holds no close.');
  });

  it('warns about an old close', () => {
    const read = readMessage(message('close', { state: { state: state(2, 'Close'), authorization: 'x' } }), ctx(list([channelJson()])));
    expect(read && 'review' in read && read.review.warning).toBe('This close is older than your last trade.');
  });

  it('refuses a state of another channel or shape', () => {
    expect(errorOf(message('close', { state: { state: { ...state(4, 'Close'), channel_id: 'c2' } } }))).toBe(damaged);
    expect(errorOf(message('close', { state: { state: { ...state(4, 'Close'), balances: [] } } }))).toBe(damaged);
    expect(errorOf(message('finish', { lock_in: { state: { ...state(5), balances: [{ sats: 1, shares: [1] }, { sats: 1, shares: [1] }] } } }))).toBe(
      damaged,
    );
  });
});
