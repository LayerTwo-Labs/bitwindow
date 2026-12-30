// @vitest-environment node

import { readFile } from 'node:fs/promises';
import { create, toBinary } from '@bufbuild/protobuf';
import { beforeAll, describe, expect, it } from 'vitest';
import { BitNameDataSchema, BitNameSchema } from '@/gen/web/v1/bitnames_pb';
import { WalletSeedSchema } from '@/gen/web/v1/wallet_data_pb';
import {
  byDay,
  type ChatMessage,
  chatsOf,
  coversPostage,
  decodeEnvelope,
  decodeInbox,
  depositsToChat,
  encodeEnvelope,
  type InboxDeps,
  markRead,
  messagePayload,
  type PaymailOutput,
  paymentsPeer,
  readTimes,
  recipientCheck,
  sentToChat,
  showSats,
  signedText,
} from '@/lib/bitnames-chat';
import { toHex } from '@/lib/wallet/bytes';
import {
  bitnamesAddresses,
  bitnamesDecryptWith,
  bitnamesEncrypt,
  bitnamesEncryptionSecrets,
  bitnamesEncryptionXpubkey,
  bitnamesNameHash,
  bitnamesSignMessage,
  bitnamesVerifyMessage,
  loadWalletCore,
} from '@/lib/wallet-core';

const seed = () =>
  toBinary(
    WalletSeedSchema,
    create(WalletSeedSchema, { mnemonic: 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about' }),
  );

beforeAll(async () => {
  await loadWalletCore(await readFile(new URL('../src/gen/wallet-core/wallet_core_bg.wasm', import.meta.url)));
  carol = toHex(bitnamesNameHash('carol'));
});

const alice = 'a1'.repeat(32);
const bob = 'b0'.repeat(32);
let carol = '';

describe('message envelope', () => {
  it('round trips and keeps the desktop key order', () => {
    const p = messagePayload(alice, bob, 'hi "there"');
    expect(signedText(p)).toBe(`bitnames-message:{"version":1,"id":"${p.id}","sender":"${alice}","recipient":"${bob}","text":"hi \\"there\\""}`);
    const e = { ...p, key: 'k', signature: 'ab'.repeat(64) };
    expect(decodeEnvelope(encodeEnvelope(e))).toEqual(e);
  });

  it('round trips the sender name, and decodes a message without one', () => {
    const e = { ...messagePayload(alice, bob, 'x'), key: 'k', signature: 'ab'.repeat(64) };
    expect(decodeEnvelope(encodeEnvelope({ ...e, name: 'alice' }))).toEqual({ ...e, name: 'alice' });
    expect(encodeEnvelope(e)).not.toContain('"name"');
    expect(decodeEnvelope(encodeEnvelope(e))).toEqual(e);
  });

  it('rejects other text', () => {
    const e = { ...messagePayload(alice, bob, 'x'), key: 'k', signature: 'ab'.repeat(64) };
    expect(decodeEnvelope('hello')).toBeUndefined();
    expect(decodeEnvelope('bitnames-message:{')).toBeUndefined();
    expect(decodeEnvelope(encodeEnvelope({ ...e, sender: 'alice' }))).toBeUndefined();
    expect(decodeEnvelope(encodeEnvelope({ ...e, id: 'not-a-uuid' }))).toBeUndefined();
    expect(decodeEnvelope(encodeEnvelope({ ...e, signature: 'ab' }))).toBeUndefined();
  });
});

describe('inbox decode', () => {

  function setup() {
    const [aliceAddr, bobAddr] = bitnamesAddresses(seed(), 0, 2);
    const secret = bitnamesEncryptionSecrets(seed(), 1, 1)[0];
    const records = new Map([
      [alice, create(BitNameSchema, { plaintextName: 'alice', owner: aliceAddr })],
      [carol, create(BitNameSchema, { owner: aliceAddr })],
    ]);
    const deps: InboxDeps = {
      owners: new Map([[bob, toHex(bobAddr)]]),
      decrypt: (owner, memo) => {
        if (owner !== toHex(bobAddr)) {
          return undefined;
        }
        try {
          return new TextDecoder().decode(bitnamesDecryptWith(secret, memo));
        } catch {
          return undefined;
        }
      },
      signer: (key, signature, text) => toHex(bitnamesVerifyMessage({ verifying_key: key, signature }, text)),
      record: async (hash) => records.get(hash),
    };
    const memo = (text: string, signerIndex = 0, recipient = bob, sender = alice, name?: string) => {
      const p = messagePayload(sender, recipient, text);
      const auth = bitnamesSignMessage(seed(), signerIndex, signedText(p));
      const plain = encodeEnvelope({ ...p, key: auth.verifying_key, signature: auth.signature, name });
      return bitnamesEncrypt(bitnamesEncryptionXpubkey(seed(), 1), new TextEncoder().encode(plain));
    };
    const out = (txid: string, m: Uint8Array, address = toHex(bobAddr)): PaymailOutput => ({ txid, vout: 0, address, valueSats: 15_000n, memo: m, time: 100, deposit: false });
    return { deps, memo, out, bobAddr };
  }

  it('keeps a message signed by the sender owner', async () => {
    const { deps, memo, out } = setup();
    expect(await decodeInbox([out('aa', memo('Here is my share.'))], deps)).toEqual([
      { key: 'aa:0', peer: 'alice', mine: false, text: 'Here is my share.', sats: 15_000n, time: 100, state: 'received' },
    ]);
  });

  it('names the sender by the name in the message when it hashes to the sender', async () => {
    const { deps, memo, out } = setup();
    const res = await decodeInbox([out('aa', memo('Hi', 0, bob, carol, 'carol'))], deps);
    expect(res.map((m) => m.peer)).toEqual(['carol']);
  });

  it('shows the sender hash for a forged name, and for a message with no name', async () => {
    const { deps, memo, out } = setup();
    const res = await decodeInbox([out('aa', memo('Hi', 0, bob, carol, 'mallory')), out('bb', memo('Hi', 0, bob, carol))], deps);
    expect(res.map((m) => m.peer)).toEqual([carol.slice(0, 8), carol.slice(0, 8)]);
  });

  it('shows the sender hash for a message with an empty name', async () => {
    const { deps, memo, out } = setup();
    const res = await decodeInbox([out('aa', memo('Hi', 0, bob, carol, ''))], deps);
    expect(res.map((m) => m.peer)).toEqual([carol.slice(0, 8)]);
  });

  it('drops forged, foreign and plain memos', async () => {
    const { deps, memo, out } = setup();
    const plain = bitnamesEncrypt(bitnamesEncryptionXpubkey(seed(), 1), new TextEncoder().encode('just text'));
    const res = await decodeInbox(
      [
        out('01', memo('signed by another key', 5)),
        out('02', memo('to another name', 0, alice)),
        out('03', plain),
        out('04', new Uint8Array([1, 2, 3])),
        out('05', memo('to another address'), '00'.repeat(20)),
      ],
      deps,
    );
    expect(res).toEqual([]);
  });
});

describe('deposit payments', () => {
  const owner = '11'.repeat(20);
  const deposit = (txid: string, depositL1Height: number | undefined, address = owner): PaymailOutput => ({
    txid,
    vout: 0,
    address,
    valueSats: 15_000n,
    memo: new Uint8Array(),
    time: 100,
    deposit: true,
    depositL1Height,
  });

  it('shows a deposit to a name of the wallet as a payment with no text and no sender', () => {
    expect(depositsToChat([deposit('aa', 1_000)], new Map([[owner, 'alice']]), 1_012)).toEqual([
      {
        key: 'aa:0',
        peer: paymentsPeer,
        mine: false,
        text: '',
        sats: 15_000n,
        time: 100,
        state: 'received',
        payment: { to: 'alice', blocks: 12 },
      },
    ]);
  });

  it('drops a deposit to another address and every memo output', () => {
    const memo: PaymailOutput = { ...deposit('bb', 1), deposit: false };
    expect(depositsToChat([deposit('aa', 1, '22'.repeat(20)), memo], new Map([[owner, 'alice']]), 100)).toEqual([]);
  });

  it('leaves deposits out of the message decode', async () => {
    const deps: InboxDeps = {
      owners: new Map(),
      decrypt: () => {
        throw new Error('a deposit has no memo');
      },
      signer: () => '',
      record: async () => undefined,
    };
    expect(await decodeInbox([deposit('aa', 1)], deps)).toEqual([]);
  });
});

describe('postage', () => {
  const record = (data: Partial<{ paymailFeeSats: bigint; encryptionXpubkey: Uint8Array }>) =>
    create(BitNameSchema, { owner: new Uint8Array(20).fill(1), data: create(BitNameDataSchema, data) });

  it('checks that a nickname can get messages', () => {
    expect(recipientCheck('', undefined)).toEqual({ kind: 'empty' });
    expect(recipientCheck('bob', undefined)).toEqual({ kind: 'waiting' });
    expect(recipientCheck('bobb', null)).toEqual({ kind: 'notFound', name: 'bobb' });
    expect(recipientCheck('bob', record({ encryptionXpubkey: new Uint8Array(64) }))).toEqual({ kind: 'noPostage', name: 'bob' });
    expect(recipientCheck('bob', record({ paymailFeeSats: 500n }))).toEqual({ kind: 'noKey', name: 'bob' });
    expect(recipientCheck('bob', record({ paymailFeeSats: 500n, encryptionXpubkey: new Uint8Array(64) }))).toMatchObject({
      kind: 'ok',
      postage: 500n,
    });
  });

  it('needs the postage and shows only sats above it', () => {
    expect(coversPostage(499n, 500n)).toBe(false);
    expect(coversPostage(500n, 500n)).toBe(true);
    expect(showSats(500n, 500n)).toBe(false);
    expect(showSats(15_000n, 500n)).toBe(true);
    expect(showSats(1n, undefined)).toBe(true);
  });
});

describe('chats', () => {
  const m = (peer: string, time: number, mine = false): ChatMessage => ({
    key: `${peer}${time}`,
    peer,
    mine,
    text: 't',
    sats: 0n,
    time,
    state: mine ? 'sent' : 'received',
  });

  it('groups by peer, newest chat first, and counts unread received messages', () => {
    const chats = chatsOf([m('bob', 10), m('carol', 30), m('bob', 40), m('bob', 50, true)], (p) => (p === 'bob' ? 20 : 0));
    expect(chats.map((c) => [c.peer, c.unread, c.last.time])).toEqual([
      ['bob', 1, 50],
      ['carol', 1, 30],
    ]);
  });

  it('splits by day', () => {
    const now = new Date(2026, 11, 30, 15).getTime() / 1000;
    const yesterday = new Date(2026, 11, 29, 19, 40).getTime() / 1000;
    expect(byDay([m('bob', yesterday), m('bob', now - 60), m('bob', now)], now).map((d) => [d.day, d.messages.length])).toEqual([
      ['Yesterday', 1],
      ['Today', 2],
    ]);
  });

  it('shows a sent message as waiting until a block holds it', () => {
    const sent = [{ txid: 'aa', recipient: 'bob', text: 'hi', amountSats: 500n, sentAt: 10 }];
    expect(sentToChat(sent, new Set())[0].state).toBe('waiting');
    expect(sentToChat(sent, new Set(['aa']))[0]).toEqual({ key: 'aa', peer: 'bob', mine: true, text: 'hi', sats: 500n, time: 10, state: 'sent' });
  });

  it('keeps the read times', () => {
    const items = new Map<string, string>();
    const store = { getItem: (k: string) => items.get(k) ?? null, setItem: (k: string, v: string) => void items.set(k, v) };
    markRead(store, 'bob', 5);
    markRead(store, 'carol', 7);
    expect(readTimes(store)).toEqual({ bob: 5, carol: 7 });
  });
});
