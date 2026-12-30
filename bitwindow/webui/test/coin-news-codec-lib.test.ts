import { describe, expect, it } from 'vitest';
import {
  CoinNewsInputError,
  commentSignatureLen,
  commentTlvs,
  encodeComment,
  encodeReaction,
  encodeStory,
  itemId,
  textLen,
} from '@/lib/coin-news-codec';
import { toHex } from '@/lib/wallet/bytes';

const parent = Uint8Array.from({ length: 12 }, (_, i) => i + 1);
const story = { topic: 'deadbeef', headline: 'Hello CoinNews', content: '', url: '', lang: '', subtype: 0, nsfw: false };

// The bytes of the node codec (coinnews/codec) for the same input.
describe('coin news codec', () => {
  it('encodes a story with its TLVs in the order of the node', () => {
    const bytes = encodeStory({ ...story, content: 'Body text', url: 'https://x.y', subtype: 2, nsfw: true });
    expect(toHex(bytes)).toBe(
      '434e02deadbeef0e48656c6c6f20436f696e4e6577730209426f64792074657874010b68747470733a2f2f782e79050102040101',
    );
  });

  it('gives a long body a three-byte length', () => {
    const bytes = encodeStory({ ...story, headline: 'H', content: 'a'.repeat(300) });
    expect(toHex(bytes.slice(0, 14))).toBe('434e02deadbeef014802fd2c0161');
    expect(bytes.length).toBe(313);
  });

  it('encodes a comment and the TLV section that its signature covers', () => {
    const tlvs = commentTlvs({ body: ' Nice post ', url: 'https://a.b', lang: '', replyQuote: '' });
    const signature = Uint8Array.from([...new Uint8Array(32).fill(0x11), ...new Uint8Array(64).fill(0x22)]);
    expect(toHex(encodeComment(parent, signature, tlvs))).toBe(
      `434e030102030405060708090a0b0c${'11'.repeat(32)}${'22'.repeat(64)}02094e69636520706f7374010b68747470733a2f2f612e62`,
    );
    expect(toHex(commentTlvs({ body: 'Nice post', url: '', lang: '', replyQuote: '' }))).toBe('02094e69636520706f7374');
    expect(commentSignatureLen).toBe(96);
  });

  it('encodes a reaction', () => {
    expect(toHex(encodeReaction(parent, '🔥'))).toBe('434e070102030405060708090a0b0c04f09f94a5');
  });

  it('refuses the fields that the node refuses', () => {
    expect(() => encodeStory({ ...story, headline: ' ' })).toThrow(CoinNewsInputError);
    expect(() => encodeStory({ ...story, headline: 'x'.repeat(65) })).toThrow('headline cannot be longer than 64 bytes');
    expect(() => encodeStory({ ...story, topic: 'beef' })).toThrow('topic must be 4-byte hex');
    expect(() => commentTlvs({ body: '  ', url: '', lang: '', replyQuote: '' })).toThrow('comment must have a body or url');
    expect(() => encodeReaction(parent, '')).toThrow('empty emoji');
    expect(() => encodeReaction(parent, '🔥'.repeat(9))).toThrow('emoji is 36 bytes, max 32');
    expect(() => itemId('0102', 'parent_id')).toThrow('parent_id must be 12-byte hex');
    expect(() => encodeComment(parent, new Uint8Array(95), new Uint8Array())).toThrow(CoinNewsInputError);
    expect(() => encodeStory({ ...story, content: 'a'.repeat(8189) })).toThrow('the limit is 8192');
    expect(encodeStory({ ...story, content: 'a'.repeat(8188) }).length).toBe(8188 + 4 + 22);
  });

  it('counts characters as code points', () => {
    expect(textLen('a🔥é')).toBe(3);
  });
});
