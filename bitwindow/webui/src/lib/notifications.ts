import type { WatchResponse } from '@/gen/notification/v1/notification_pb';
import { SystemEvent_Type, TimestampEvent_Type, TransactionEvent_Type } from '@/gen/notification/v1/notification_pb';
import { compactDuration } from '@/lib/network';

export type NotificationKind = 'info' | 'success' | 'error';
export type NotificationLink = { text: string; url: string };
export type NotificationItem = {
  id: string;
  title: string;
  content: string;
  kind: NotificationKind;
  timestamp: number;
  links: NotificationLink[];
};
export type NewNotification = {
  title: string;
  content: string;
  kind: NotificationKind;
  links?: NotificationLink[];
  id?: string;
};
export type NotificationState = { history: NotificationItem[]; toasts: NotificationItem[] };

export const historyKey = 'bitwindow.notifications';
export const toastLimit = 3;
export const toastMs = 5000;

type HistoryStorage = Pick<Storage, 'getItem' | 'setItem'>;

export type NotificationStore = ReturnType<typeof createNotificationStore>;

/** The bell history and the toasts on screen. The history stays in storage over a reload. */
export function createNotificationStore(storage: () => HistoryStorage | null, now: () => number = Date.now) {
  let state: NotificationState | null = null;
  let seq = 0;
  const listeners = new Set<() => void>();

  const read = (): NotificationState => {
    if (state === null) {
      const raw = storage()?.getItem(historyKey);
      state = { history: raw ? (JSON.parse(raw) as NotificationItem[]) : [], toasts: [] };
    }
    return state;
  };

  const write = (next: NotificationState) => {
    const historyChanged = next.history !== state?.history;
    state = next;
    if (historyChanged) {
      storage()?.setItem(historyKey, JSON.stringify(next.history));
    }
    for (const listener of listeners) {
      listener();
    }
  };

  const closeToast = (id: string) => {
    const current = read();
    if (current.toasts.some((t) => t.id === id)) {
      write({ ...current, toasts: current.toasts.filter((t) => t.id !== id) });
    }
  };

  return {
    snapshot: read,
    subscribe(listener: () => void): () => void {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
    /** Takes the history that another tab wrote. */
    reload() {
      const raw = storage()?.getItem(historyKey);
      state = { history: raw ? (JSON.parse(raw) as NotificationItem[]) : [], toasts: read().toasts };
      for (const listener of listeners) {
        listener();
      }
    },
    /** Adds an item to the history and shows it as a toast. An id that is in the history already adds nothing. */
    add(input: NewNotification) {
      const current = read();
      if (input.id !== undefined && current.history.some((n) => n.id === input.id)) {
        return;
      }
      const timestamp = now();
      const item: NotificationItem = {
        id: input.id ?? `${timestamp}-${seq++}`,
        title: input.title,
        content: input.content,
        kind: input.kind,
        timestamp,
        links: input.links ?? [],
      };
      write({ history: [item, ...current.history], toasts: [item, ...current.toasts].slice(0, toastLimit) });
      setTimeout(() => closeToast(item.id), toastMs);
    },
    closeToast,
    dismiss(id: string) {
      const current = read();
      write({ ...current, history: current.history.filter((n) => n.id !== id) });
    },
    clearAll() {
      write({ ...read(), history: [] });
    },
  };
}

export const notifications = createNotificationStore(() => (typeof window === 'undefined' ? null : window.localStorage));

export const emptyNotifications: NotificationState = { history: [], toasts: [] };

/** "just now" under one minute, else a compact age such as "3m ago". */
export function notificationAge(timestamp: number, now: number): string {
  const ms = now - timestamp;
  return ms < 60_000 ? 'just now' : `${compactDuration(ms / 1000)} ago`;
}

function formatEventAmount(sats: bigint): string {
  return (Number(sats) / 100_000_000).toFixed(8);
}

function shortTxid(txid: string): string {
  return txid.length <= 16 ? txid : `${txid.slice(0, 8)}...${txid.slice(-8)}`;
}

/** The item that a Watch event shows, or null for an event that shows nothing. */
export function notificationFromEvent(
  event: WatchResponse,
  symbol: string,
  txUrl: ((txid: string) => string) | undefined,
): NewNotification | null {
  const item = eventContent(event, symbol, txUrl);
  return item && { ...item, id: eventId(event) };
}

function eventId(event: WatchResponse): string {
  const at = event.timestamp ? `${event.timestamp.seconds}.${event.timestamp.nanos}` : '';
  return `watch:${at}:${JSON.stringify(event.event, (_, v) => (typeof v === 'bigint' ? `${v}` : v))}`;
}

function eventContent(
  event: WatchResponse,
  symbol: string,
  txUrl: ((txid: string) => string) | undefined,
): NewNotification | null {
  const { case: kind, value } = event.event;
  if (kind === 'transaction') {
    const titles: Partial<Record<TransactionEvent_Type, [string, string]>> = {
      [TransactionEvent_Type.RECEIVED]: ['Transaction Received', `Received ${formatEventAmount(value.amountSats)} ${symbol}`],
      [TransactionEvent_Type.SENT]: ['Transaction Sent', `Sent ${formatEventAmount(value.amountSats)} ${symbol}`],
      [TransactionEvent_Type.CONFIRMED]: ['Transaction Confirmed', `Transaction ${shortTxid(value.txid)} confirmed`],
    };
    const text = titles[value.type];
    if (!text) {
      return null;
    }
    return {
      title: text[0],
      content: text[1],
      kind: 'info',
      links: value.txid !== '' && txUrl ? [{ text: 'View transaction', url: txUrl(value.txid) }] : [],
    };
  }
  if (kind === 'timestampEvent') {
    if (value.type === TimestampEvent_Type.CREATED) {
      return { title: 'Timestamp Created', content: `File "${value.filename}" timestamped`, kind: 'success' };
    }
    if (value.type === TimestampEvent_Type.CONFIRMED) {
      return { title: 'Timestamp Confirmed', content: `Timestamp for "${value.filename}" confirmed`, kind: 'success' };
    }
    return null;
  }
  if (kind === 'system') {
    const titles: Partial<Record<SystemEvent_Type, [string, NotificationKind]>> = {
      [SystemEvent_Type.SERVICE_CONNECTED]: ['Service Connected', 'success'],
      [SystemEvent_Type.SERVICE_DISCONNECTED]: ['Service Disconnected', 'error'],
      [SystemEvent_Type.SYNC_COMPLETED]: ['Sync Completed', 'success'],
      [SystemEvent_Type.BLOCK_FOUND]: ['Block Found', 'success'],
      [SystemEvent_Type.DEPOSIT_DROPPED]: ['Deposit Dropped', 'error'],
    };
    const [title, type] = titles[value.type] ?? ['System Event', 'info'];
    return { title, content: value.message, kind: type };
  }
  return null;
}
