import type { BitName } from '@/gen/web/v1/bitnames_pb';
import { depositBlocks } from '@/lib/bitnames-pay';
import { toHex } from '@/lib/wallet/bytes';
import { bitnamesNameHash } from '@/lib/wallet-core';

/** The plaintext of a memo starts with this, as the BitWindow desktop chat writes it. */
export const messagePrefix = 'bitnames-message:';

const messageVersion = 1;

/** The signed part of a message. Name hashes are hex. */
export interface MessagePayload {
  version: typeof messageVersion;
  /** UUID v4. */
  id: string;
  sender: string;
  recipient: string;
  text: string;
}

/** A message with the signature of the owner of its sender name. */
export interface Envelope extends MessagePayload {
  /** Verifying key, as the node RPC `sign_arbitrary_msg_as_addr` gives it. */
  key: string;
  /** 128 hex characters. */
  signature: string;
  /** Plaintext name of the sender. Outside the signed part: the receiver trusts it only when it hashes to `sender`. */
  name?: string;
}

export function messagePayload(sender: string, recipient: string, text: string): MessagePayload {
  return { version: messageVersion, id: crypto.randomUUID(), sender, recipient, text };
}

/** The text the sender signs. Key order matches the desktop chat. */
export function signedText(p: MessagePayload): string {
  return messagePrefix + JSON.stringify({ version: p.version, id: p.id, sender: p.sender, recipient: p.recipient, text: p.text });
}

export function encodeEnvelope(e: Envelope): string {
  return (
    messagePrefix +
    JSON.stringify({
      version: e.version,
      id: e.id,
      sender: e.sender,
      recipient: e.recipient,
      text: e.text,
      key: e.key,
      signature: e.signature,
      name: e.name,
    })
  );
}

const hashPattern = /^[0-9a-f]{64}$/;
const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

/** The envelope in a memo plaintext. Unset for any other text. */
export function decodeEnvelope(text: string): Envelope | undefined {
  if (!text.startsWith(messagePrefix)) {
    return undefined;
  }
  let d: unknown;
  try {
    d = JSON.parse(text.slice(messagePrefix.length));
  } catch {
    return undefined;
  }
  if (typeof d !== 'object' || d === null) {
    return undefined;
  }
  const r = d as Record<string, unknown>;
  const ok =
    r.version === messageVersion &&
    typeof r.id === 'string' &&
    uuidPattern.test(r.id) &&
    typeof r.sender === 'string' &&
    hashPattern.test(r.sender) &&
    typeof r.recipient === 'string' &&
    hashPattern.test(r.recipient) &&
    typeof r.text === 'string' &&
    typeof r.key === 'string' &&
    typeof r.signature === 'string' &&
    /^[0-9a-fA-F]{128}$/.test(r.signature);
  if (!ok) {
    return undefined;
  }
  return {
    version: messageVersion,
    id: r.id as string,
    sender: r.sender as string,
    recipient: r.recipient as string,
    text: r.text as string,
    key: r.key as string,
    signature: r.signature as string,
    ...(typeof r.name === 'string' && r.name !== '' ? { name: r.name } : {}),
  };
}

/** The sender name of `e` when it hashes to the sender, else unset. */
function senderName(e: Envelope): string | undefined {
  return e.name !== undefined && toHex(bitnamesNameHash(e.name)) === e.sender ? e.name : undefined;
}

/** Whether a nickname can get messages. */
export type RecipientCheck =
  | { kind: 'empty' }
  | { kind: 'waiting' }
  | { kind: 'notFound'; name: string }
  | { kind: 'noPostage'; name: string }
  | { kind: 'noKey'; name: string }
  | { kind: 'ok'; name: string; postage: bigint; owner: Uint8Array; encryptionKey: Uint8Array };

/** `record` is the chain record of `name`: unset while it loads, null when nobody holds the name. */
export function recipientCheck(name: string, record: BitName | null | undefined): RecipientCheck {
  if (name === '') {
    return { kind: 'empty' };
  }
  if (record === undefined) {
    return { kind: 'waiting' };
  }
  if (record === null || record.owner.length === 0) {
    return { kind: 'notFound', name };
  }
  const postage = record.data?.paymailFeeSats;
  if (postage === undefined) {
    return { kind: 'noPostage', name };
  }
  const key = record.data?.encryptionXpubkey;
  if (key === undefined || key.length === 0) {
    return { kind: 'noKey', name };
  }
  return { kind: 'ok', name, postage, owner: record.owner, encryptionKey: key };
}

/** A message must pay at least the postage of the receiver. */
export function coversPostage(amountSats: bigint, postage: bigint): boolean {
  return amountSats >= postage;
}

/** A bubble shows its sats only when they are more than the postage. */
export function showSats(sats: bigint, postage: bigint | undefined): boolean {
  return sats > (postage ?? 0n);
}

export type MessageState = 'received' | 'waiting' | 'sent' | 'failed';

/** The peer of the chat that holds the L1 deposits to the names of the wallet. A deposit has no sender. */
export const paymentsPeer = 'l1:payments';

/** An L1 deposit to a name of the wallet. */
export interface DepositPayment {
  /** The name of the wallet that got the deposit. */
  to: string;
  /** L1 blocks toward maturity. */
  blocks: number;
}

export interface ChatMessage {
  /** Unique in the chat. */
  key: string;
  /** Plaintext name of the other side. */
  peer: string;
  mine: boolean;
  text: string;
  sats: bigint;
  /** Unix seconds. */
  time: number;
  state: MessageState;
  /** Set for an L1 deposit. It has no text. */
  payment?: DepositPayment;
}

export interface Chat {
  peer: string;
  /** Oldest first. */
  messages: ChatMessage[];
  last: ChatMessage;
  /** Received messages after `readAt` of the peer. */
  unread: number;
}

/** The chats of `messages`, newest first. `readAt` gives the unix seconds the user last opened a chat. */
export function chatsOf(messages: ChatMessage[], readAt: (peer: string) => number): Chat[] {
  const byPeer = new Map<string, ChatMessage[]>();
  for (const m of messages) {
    byPeer.set(m.peer, [...(byPeer.get(m.peer) ?? []), m]);
  }
  return [...byPeer.entries()]
    .map(([peer, ms]) => {
      const sorted = [...ms].sort((a, b) => a.time - b.time);
      const read = readAt(peer);
      return { peer, messages: sorted, last: sorted[sorted.length - 1], unread: sorted.filter((m) => !m.mine && m.time > read).length };
    })
    .sort((a, b) => b.last.time - a.last.time);
}

function startOfDay(seconds: number): number {
  const d = new Date(seconds * 1000);
  d.setHours(0, 0, 0, 0);
  return d.getTime();
}

const dayMs = 86_400_000;

/** "14:02". */
export function timeText(seconds: number): string {
  return new Date(seconds * 1000).toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit', hourCycle: 'h23' });
}

/** "Today", "Yesterday", or the date. */
export function dayText(seconds: number, nowSeconds: number): string {
  const days = Math.round((startOfDay(nowSeconds) - startOfDay(seconds)) / dayMs);
  if (days === 0) {
    return 'Today';
  }
  if (days === 1) {
    return 'Yesterday';
  }
  return new Date(seconds * 1000).toLocaleDateString(undefined, { day: 'numeric', month: 'short' });
}

/** The time of a chat row: the clock time today, else the day. */
export function rowTimeText(seconds: number, nowSeconds: number): string {
  return startOfDay(seconds) === startOfDay(nowSeconds) ? timeText(seconds) : dayText(seconds, nowSeconds);
}

/** The messages of one chat, split by day, oldest first. */
export function byDay(messages: ChatMessage[], nowSeconds: number): { day: string; messages: ChatMessage[] }[] {
  const out: { day: string; messages: ChatMessage[] }[] = [];
  for (const m of messages) {
    const day = dayText(m.time, nowSeconds);
    const last = out[out.length - 1];
    if (last?.day === day) {
      last.messages.push(m);
    } else {
      out.push({ day, messages: [m] });
    }
  }
  return out;
}

/** The time the user last opened each chat, by peer name. */
export interface ReadStore {
  getItem(key: string): string | null;
  setItem(key: string, value: string): void;
}

const readKey = 'bitwindow.bitnames.read';

export function readTimes(store: ReadStore): Record<string, number> {
  try {
    const v: unknown = JSON.parse(store.getItem(readKey) ?? '{}');
    return typeof v === 'object' && v !== null ? (v as Record<string, number>) : {};
  } catch {
    return {};
  }
}

export function markRead(store: ReadStore, peer: string, seconds: number): void {
  store.setItem(readKey, JSON.stringify({ ...readTimes(store), [peer]: seconds }));
}

/** An output with a memo to a name of the wallet, as ListBitNamesPaymail gives it. */
export interface PaymailOutput {
  /** Hex in node order. */
  txid: string;
  vout: number;
  /** Hex of the 20 address bytes. */
  address: string;
  valueSats: bigint;
  memo: Uint8Array;
  /** Unix seconds. */
  time: number;
  deposit: boolean;
  /** L1 height of a deposit. Unset for a deposit older than the L1 index. */
  depositL1Height?: number;
}

/** What the inbox decode needs from the wallet and the chain. */
export interface InboxDeps {
  /** Owner hex of each name hash of the wallet. */
  owners: ReadonlyMap<string, string>;
  decrypt(ownerHex: string, memo: Uint8Array): string | undefined;
  /** Hex of the address that signed `text`. Throws for a bad signature. */
  signer(key: string, signature: string, text: string): string;
  /** The chain record of a name hash. Unset when nobody holds it. */
  record(nameHash: string): Promise<BitName | undefined>;
}

/**
 * The messages in `paymail` that decrypt to an envelope for a name of the wallet, signed by the owner of its sender name.
 * Other outputs are no messages and drop out.
 */
export async function decodeInbox(paymail: PaymailOutput[], deps: InboxDeps): Promise<ChatMessage[]> {
  const records = new Map<string, Promise<BitName | undefined>>();
  const recordOf = (hash: string) => {
    let r = records.get(hash);
    if (r === undefined) {
      r = deps.record(hash);
      records.set(hash, r);
    }
    return r;
  };
  const out: ChatMessage[] = [];
  for (const p of paymail) {
    if (p.deposit) {
      continue;
    }
    const plain = deps.decrypt(p.address, p.memo);
    const e = plain === undefined ? undefined : decodeEnvelope(plain);
    if (e === undefined || deps.owners.get(e.recipient) !== p.address) {
      continue;
    }
    let signer: string;
    try {
      signer = deps.signer(e.key, e.signature, signedText(e));
    } catch {
      continue;
    }
    const sender = await recordOf(e.sender);
    if (sender === undefined || hex(sender.owner) !== signer) {
      continue;
    }
    out.push({
      key: `${p.txid}:${p.vout}`,
      peer: senderName(e) ?? (sender.plaintextName || e.sender.slice(0, 8)),
      mine: false,
      text: e.text,
      sats: p.valueSats,
      time: p.time,
      state: 'received',
    });
  }
  return out;
}

/** The deposits in `paymail` to the names of the wallet. `names` gives the name of each owner hex. */
export function depositsToChat(paymail: PaymailOutput[], names: ReadonlyMap<string, string>, l1Tip: number): ChatMessage[] {
  return paymail.flatMap((p) => {
    const to = names.get(p.address);
    if (!p.deposit || to === undefined) {
      return [];
    }
    return [
      {
        key: `${p.txid}:${p.vout}`,
        peer: paymentsPeer,
        mine: false,
        text: '',
        sats: p.valueSats,
        time: p.time,
        state: 'received',
        payment: { to, blocks: depositBlocks(p.depositL1Height, l1Tip) },
      },
    ];
  });
}

function hex(bytes: Uint8Array): string {
  return Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
}

/** A message the wallet sent, from the vault copy of its text. */
export interface SentCopy {
  txid: string;
  recipient: string;
  text: string;
  amountSats: bigint;
  sentAt: number;
}

/** The sent messages as chat messages: sent once a block holds them, else waiting. */
export function sentToChat(sent: SentCopy[], confirmed: ReadonlySet<string>): ChatMessage[] {
  return sent.map((s) => ({
    key: s.txid,
    peer: s.recipient,
    mine: true,
    text: s.text,
    sats: s.amountSats,
    time: s.sentAt,
    state: confirmed.has(s.txid) ? 'sent' : 'waiting',
  }));
}
