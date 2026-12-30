import { headlineMaxBytes } from '@/lib/news';

const magic = [0x43, 0x4e];
const topicLen = 4;
const itemIdLen = 12;
const emojiMaxBytes = 32;
/** Most bytes of the TLV section of a message (spec §9). */
export const tlvMaxBytes = 8 * 1024;

/** Author key and signature of a comment: `author_xpk(32) ‖ sig(64)`. */
export const commentSignatureLen = 96;

enum TypeTag {
  Story = 0x02,
  Comment = 0x03,
  Reaction = 0x07,
}

enum TlvTag {
  Url = 0x01,
  Body = 0x02,
  Lang = 0x03,
  Nsfw = 0x04,
  Subtype = 0x05,
  ReplyQuote = 0x07,
}

type Tlv = { tag: TlvTag; value: Uint8Array };

/** A CoinNews payload that has a wrong field. */
export class CoinNewsInputError extends Error {}

const utf8 = (text: string) => new TextEncoder().encode(text);

function compactSize(n: number): number[] {
  if (n < 0xfd) {
    return [n];
  }
  if (n <= 0xffff) {
    return [0xfd, n & 0xff, n >> 8];
  }
  return [0xfe, n & 0xff, (n >> 8) & 0xff, (n >> 16) & 0xff, n >>> 24];
}

function concat(parts: (Uint8Array | number[])[]): Uint8Array {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of parts) {
    out.set(p, at);
    at += p.length;
  }
  return out;
}

function sized(bytes: Uint8Array): Uint8Array {
  return concat([compactSize(bytes.length), bytes]);
}

function tlvBytes(tlvs: Tlv[]): Uint8Array {
  const bytes = concat(tlvs.flatMap((t) => [[t.tag], sized(t.value)]));
  if (bytes.length > tlvMaxBytes) {
    throw new CoinNewsInputError(`the text is ${bytes.length} bytes, the limit is ${tlvMaxBytes}`);
  }
  return bytes;
}

function hexBytes(hex: string, len: number, field: string): Uint8Array {
  if (!new RegExp(`^[0-9a-fA-F]{${len * 2}}$`).test(hex)) {
    throw new CoinNewsInputError(`${field} must be ${len}-byte hex`);
  }
  return Uint8Array.from(hex.match(/../g) ?? [], (h) => Number.parseInt(h, 16));
}

/** The 12 bytes of a hex item ID. */
export function itemId(hex: string, field: string): Uint8Array {
  return hexBytes(hex, itemIdLen, field);
}

export interface StoryInput {
  /** Hex of the 4-byte topic. */
  topic: string;
  headline: string;
  content: string;
  url: string;
  lang: string;
  subtype: number;
  nsfw: boolean;
}

/** `"CN" ‖ 0x02 ‖ topic(4) ‖ headline ‖ tlv*`, the TLVs in the order body, url, lang, subtype, nsfw. */
export function encodeStory(story: StoryInput): Uint8Array {
  if (story.headline.trim() === '') {
    throw new CoinNewsInputError('headline must be set');
  }
  const headline = utf8(story.headline);
  if (headline.length > headlineMaxBytes) {
    throw new CoinNewsInputError(`headline cannot be longer than ${headlineMaxBytes} bytes`);
  }
  const tlvs: Tlv[] = [];
  if (story.content !== '') {
    tlvs.push({ tag: TlvTag.Body, value: utf8(story.content) });
  }
  if (story.url !== '') {
    tlvs.push({ tag: TlvTag.Url, value: utf8(story.url) });
  }
  if (story.lang !== '') {
    tlvs.push({ tag: TlvTag.Lang, value: utf8(story.lang) });
  }
  if (story.subtype !== 0) {
    tlvs.push({ tag: TlvTag.Subtype, value: Uint8Array.of(story.subtype & 0xff) });
  }
  if (story.nsfw) {
    tlvs.push({ tag: TlvTag.Nsfw, value: Uint8Array.of(1) });
  }
  return concat([magic, [TypeTag.Story], hexBytes(story.topic, topicLen, 'topic'), sized(headline), tlvBytes(tlvs)]);
}

export interface CommentInput {
  body: string;
  url: string;
  lang: string;
  replyQuote: string;
}

/** The TLV section of a comment, which its signature covers: body (trimmed), url, lang, reply quote. */
export function commentTlvs(comment: CommentInput): Uint8Array {
  const body = comment.body.trim();
  if (body === '' && comment.url === '') {
    throw new CoinNewsInputError('comment must have a body or url');
  }
  const tlvs: Tlv[] = [];
  if (body !== '') {
    tlvs.push({ tag: TlvTag.Body, value: utf8(body) });
  }
  if (comment.url !== '') {
    tlvs.push({ tag: TlvTag.Url, value: utf8(comment.url) });
  }
  if (comment.lang !== '') {
    tlvs.push({ tag: TlvTag.Lang, value: utf8(comment.lang) });
  }
  if (comment.replyQuote !== '') {
    tlvs.push({ tag: TlvTag.ReplyQuote, value: utf8(comment.replyQuote) });
  }
  return tlvBytes(tlvs);
}

/** `"CN" ‖ 0x03 ‖ parent(12) ‖ author_xpk(32) ‖ sig(64) ‖ tlv*`. */
export function encodeComment(parent: Uint8Array, signature: Uint8Array, tlvs: Uint8Array): Uint8Array {
  if (parent.length !== itemIdLen || signature.length !== commentSignatureLen) {
    throw new CoinNewsInputError('a comment needs a 12-byte parent and a 96-byte signature');
  }
  return concat([magic, [TypeTag.Comment], parent, signature, tlvs]);
}

/** `"CN" ‖ 0x07 ‖ parent(12) ‖ emoji`. */
export function encodeReaction(parent: Uint8Array, emoji: string): Uint8Array {
  const bytes = utf8(emoji);
  if (bytes.length === 0) {
    throw new CoinNewsInputError('coinnews: empty emoji');
  }
  if (bytes.length > emojiMaxBytes) {
    throw new CoinNewsInputError(`coinnews: emoji is ${bytes.length} bytes, max ${emojiMaxBytes}`);
  }
  return concat([magic, [TypeTag.Reaction], parent, sized(bytes)]);
}

/** The characters of a text, as the comment rules count them (spec §7.1). */
export function textLen(text: string): number {
  return [...text].length;
}
