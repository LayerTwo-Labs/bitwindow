import { useMemo } from 'react';
import { daysText } from '@/lib/bitnames';
import type { ChatMessage, DepositPayment } from '@/lib/bitnames-chat';
import { nicknamesOf, useInbox } from '@/lib/bitnames-chat-queries';
import { depositMature, depositWaitText } from '@/lib/bitnames-pay';
import { useYourNames, type YourName } from '@/lib/bitnames-queries';
import { publicMode, sidechainShown } from '@/lib/mode';
import { useNetwork } from '@/lib/queries';
import type { ActivityEntry } from '@/lib/wallet-activity';

const fromSeconds = (s: number) => new Date(s * 1000);

function claimEntry(n: YourName): ActivityEntry | null {
  const claim = n.claim;
  if (claim === null) {
    return null;
  }
  const s = n.state;
  const reservedAt = fromSeconds(claim.reservedAt);
  const registeredAt = n.bitname?.registeredAt ? fromSeconds(Number(n.bitname.registeredAt.seconds)) : reservedAt;
  const base = {
    id: `bitnames:claim:${claim.reservationTxid}`,
    type: 'sent' as const,
    sats: -(claim.feeSats * 2n),
    muted: false,
    crossChain: false,
    slot: null,
    timestamp: false,
    tx: null,
    move: null,
    bitnames: { kind: 'claim' as const, nameHash: n.nameHash, state: s.kind },
  };
  switch (s.kind) {
    case 'confirming':
      return { ...base, title: `Registering ${claim.name}`, state: `${s.confirmations} of 2 confirmations`, time: reservedAt, pending: true };
    case 'lost':
      return { ...base, title: `${claim.name} is taken`, state: 'Claim lost', time: reservedAt, pending: false };
    case 'notFinal':
      return { ...base, title: `${claim.name} is yours`, state: `Final in ~${daysText(s.daysLeft)}`, time: registeredAt, pending: false };
    case 'final':
      return { ...base, title: `${claim.name} is yours`, state: null, time: registeredAt, pending: false };
  }
}

function paymentEntry(m: ChatMessage, payment: DepositPayment, l1Name: string): ActivityEntry {
  const mature = depositMature(payment.blocks);
  return {
    id: `bitnames:payment:${m.key}`,
    type: 'received',
    title: `${l1Name} payment to ${payment.to}`,
    state: mature ? null : depositWaitText(payment.blocks),
    sats: m.sats,
    time: fromSeconds(m.time),
    pending: !mature,
    muted: false,
    crossChain: false,
    slot: null,
    timestamp: false,
    tx: null,
    move: null,
    bitnames: { kind: 'payment' },
  };
}

function messageEntry(m: ChatMessage, l1Name: string): ActivityEntry {
  if (m.payment) {
    return paymentEntry(m, m.payment, l1Name);
  }
  return {
    id: `bitnames:message:${m.key}`,
    type: m.mine ? 'sent' : 'received',
    title: m.mine ? `Message to ${m.peer}` : `Message from ${m.peer}`,
    state: m.state === 'waiting' ? 'Sending' : m.state === 'failed' ? 'Failed to send' : null,
    sats: m.mine ? -m.sats : m.sats,
    time: fromSeconds(m.time),
    pending: m.state === 'waiting',
    muted: false,
    crossChain: false,
    slot: null,
    timestamp: false,
    tx: null,
    move: null,
    bitnames: { kind: 'message', peer: m.peer },
  };
}

/** The Activity rows of the BitNames claims, chat messages and L1 payments of the wallet. `l1Name` names the L1 coin. */
export function bitnamesEntries(names: YourName[], messages: ChatMessage[], l1Name: string): ActivityEntry[] {
  return [...names.flatMap((n) => claimEntry(n) ?? []), ...messages.map((m) => messageEntry(m, l1Name))];
}

const noEntries: ActivityEntry[] = [];

function usePublicBitNamesActivity(): ActivityEntry[] {
  const yours = useYourNames();
  const inbox = useInbox(nicknamesOf(yours.data));
  const l1Name = useNetwork().ticker.name;
  return useMemo(() => bitnamesEntries(yours.data?.names ?? [], inbox.data ?? [], l1Name), [yours.data, inbox.data, l1Name]);
}

/** The BitNames rows of the Activity of the wallet. Empty in node mode and in a build with no BitNames. */
export const useBitNamesActivity: () => ActivityEntry[] =
  publicMode && sidechainShown('bitnames') ? usePublicBitNamesActivity : () => noEntries;
