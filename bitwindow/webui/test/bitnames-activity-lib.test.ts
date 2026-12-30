// @vitest-environment node

import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { BitNameSchema } from '@/gen/web/v1/bitnames_pb';
import { bitnamesActivityPath, type ClaimState } from '@/lib/bitnames';
import { bitnamesEntries } from '@/lib/bitnames-activity';
import { type ChatMessage, paymentsPeer } from '@/lib/bitnames-chat';
import type { YourName } from '@/lib/bitnames-queries';

const hash = 'ab'.repeat(32);

function claimed(name: string, state: ClaimState): YourName {
  return {
    nameHash: hash,
    name,
    claim: {
      name,
      keyIndex: 0,
      reservationTxid: 'cd'.repeat(32),
      registrationTxid: 'ef'.repeat(32),
      registrationTx: new Uint8Array(),
      feeSats: 420n,
      reservedAt: 1_800_000_000,
    },
    registration: undefined,
    bitname: create(BitNameSchema, { registeredAt: { seconds: 1_800_000_600n } }),
    state,
  };
}

const message = (mine: boolean, state: ChatMessage['state']): ChatMessage => ({
  key: `${mine}${state}`,
  peer: 'bob',
  mine,
  text: 'hi',
  sats: 500n,
  time: 1_800_001_000,
  state,
});

describe('BitNames Activity rows', () => {
  it('shows each claim state with the fee of both transactions', () => {
    const rows = bitnamesEntries(
      [
        claimed('dave', { kind: 'confirming', confirmations: 1 }),
        claimed('carol', { kind: 'lost' }),
        claimed('erin', { kind: 'notFinal', block: 5, daysLeft: 3 }),
        claimed('frank', { kind: 'final', block: 5 }),
      ],
      [],
      'eCash',
    );
    expect(rows.map((r) => [r.title, r.state, r.pending, r.sats])).toEqual([
      ['Registering dave', '1 of 2 confirmations', true, -840n],
      ['carol is taken', 'Claim lost', false, -840n],
      ['erin is yours', 'Final in ~3 days', false, -840n],
      ['frank is yours', null, false, -840n],
    ]);
    expect(rows[3].time).toEqual(new Date(1_800_000_600_000));
  });

  it('skips a name with no claim in this vault', () => {
    expect(bitnamesEntries([{ ...claimed('dave', { kind: 'final', block: 5 }), claim: null }], [], 'eCash')).toEqual([]);
  });

  it('shows sent and received messages', () => {
    const rows = bitnamesEntries([], [message(true, 'waiting'), message(true, 'sent'), message(false, 'received')], 'eCash');
    expect(rows.map((r) => [r.title, r.state, r.pending, r.sats, r.type])).toEqual([
      ['Message to bob', 'Sending', true, -500n, 'sent'],
      ['Message to bob', null, false, -500n, 'sent'],
      ['Message from bob', null, false, 500n, 'received'],
    ]);
  });

  it('shows an L1 payment as waiting until 50 L1 blocks, then as received', () => {
    const payment = (blocks: number): ChatMessage => ({
      ...message(false, 'received'),
      key: `pay${blocks}`,
      peer: paymentsPeer,
      text: '',
      sats: 15_000n,
      payment: { to: 'alice', blocks },
    });
    const rows = bitnamesEntries([], [payment(12), payment(50)], 'eCash');
    expect(rows.map((r) => [r.title, r.state, r.pending, r.sats, r.type, r.bitnames])).toEqual([
      ['eCash payment to alice', 'Waiting (12 of 50 blocks)', true, 15_000n, 'received', { kind: 'payment' }],
      ['eCash payment to alice', null, false, 15_000n, 'received', { kind: 'payment' }],
    ]);
  });

  it('opens the claim receipt, the name page or the chat', () => {
    expect(bitnamesActivityPath({ kind: 'claim', nameHash: hash, state: 'confirming' })).toBe(`/chain?name=bitnames&tab=claim&hash=${hash}`);
    expect(bitnamesActivityPath({ kind: 'claim', nameHash: hash, state: 'lost' })).toBe(`/chain?name=bitnames&tab=claim&hash=${hash}`);
    expect(bitnamesActivityPath({ kind: 'claim', nameHash: hash, state: 'final' })).toBe(`/chain?name=bitnames&tab=name&hash=${hash}`);
    expect(bitnamesActivityPath({ kind: 'message', peer: 'bob' })).toBe('/chain?name=bitnames&tab=messages&peer=bob');
    expect(bitnamesActivityPath({ kind: 'payment' })).toBe('/chain?name=bitnames&tab=messages&peer=l1%3Apayments');
  });
});
