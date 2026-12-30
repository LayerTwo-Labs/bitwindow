import { useMemo } from 'react';
import { daysText } from '@/lib/bitnames';
import type { ChatMessage } from '@/lib/bitnames-chat';
import { nicknamesOf, useInbox } from '@/lib/bitnames-chat-queries';
import { useYourNames, type YourName } from '@/lib/bitnames-queries';
import { publicMode } from '@/lib/mode';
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

function messageEntry(m: ChatMessage): ActivityEntry {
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

/** The Activity rows of the BitNames claims and chat messages of the wallet. */
export function bitnamesEntries(names: YourName[], messages: ChatMessage[]): ActivityEntry[] {
  return [...names.flatMap((n) => claimEntry(n) ?? []), ...messages.map(messageEntry)];
}

const noEntries: ActivityEntry[] = [];

function usePublicBitNamesActivity(): ActivityEntry[] {
  const yours = useYourNames();
  const inbox = useInbox(nicknamesOf(yours.data));
  return useMemo(() => bitnamesEntries(yours.data?.names ?? [], inbox.data ?? []), [yours.data, inbox.data]);
}

/** The BitNames rows of the Activity of the wallet. Empty in node mode. */
export const useBitNamesActivity: () => ActivityEntry[] = publicMode ? usePublicBitNamesActivity : () => noEntries;
