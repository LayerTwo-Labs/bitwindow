'use client';

import { useCallback, useEffect, useState, useSyncExternalStore } from 'react';
import { BellIcon, CheckCircleIcon, CloseIcon, InfoIcon, WarningCircleIcon } from '@/components/icons';
import { cx, Popover } from '@/components/ui';
import { NotificationService } from '@/gen/notification/v1/notification_pb';
import { useExplorer } from '@/lib/core-network';
import {
  emptyNotifications,
  historyKey,
  type NotificationItem,
  type NotificationKind,
  type NotificationLink,
  type NotificationState,
  notificationAge,
  notificationFromEvent,
  notifications,
} from '@/lib/notifications';
import { useNetwork } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';
import { useStream } from '@/lib/stream';

function subscribe(listener: () => void): () => void {
  const stop = notifications.subscribe(listener);
  const onStorage = (e: StorageEvent) => e.key === historyKey && notifications.reload();
  window.addEventListener('storage', onStorage);
  return () => {
    stop();
    window.removeEventListener('storage', onStorage);
  };
}

function useNotifications(): NotificationState {
  return useSyncExternalStore(subscribe, notifications.snapshot, () => emptyNotifications);
}

/** Adds each event of the bitwindowd notification stream to the bell. */
export function useNotificationStream() {
  const client = useBitwindowdClient(NotificationService);
  const { ticker } = useNetwork();
  const explorer = useExplorer();
  useStream(
    (signal) => client.watch({}, { signal }),
    (event) => {
      const item = notificationFromEvent(event, ticker.symbol, explorer?.tx);
      if (item) {
        notifications.add(item);
      }
    },
  );
}

/** Adds a notification for a transaction this app sent, with a link to the explorer. */
export function useNotifyTx(): (title: string, txid: string, kind?: NotificationKind) => void {
  const explorer = useExplorer();
  return useCallback(
    (title, txid, kind = 'info') =>
      notifications.add({
        title,
        content: txid,
        kind,
        links: explorer ? [{ text: 'View transaction', url: explorer.tx(txid) }] : [],
      }),
    [explorer],
  );
}

const kindIcon = { info: InfoIcon, success: CheckCircleIcon, error: WarningCircleIcon };
const kindColor = { info: 'text-info', success: 'text-positive', error: 'text-negative' };

function KindIcon({ kind }: { kind: NotificationKind }) {
  const Icon = kindIcon[kind];
  return <Icon size={14} className={cx('mt-0.5 shrink-0', kindColor[kind])} />;
}

function LinkText({ link }: { link: NotificationLink }) {
  return (
    <a href={link.url} target="_blank" rel="noopener noreferrer" className="mt-1 block text-[12px] text-accent underline">
      {link.text}
    </a>
  );
}

function useNow(): number {
  const [now, setNow] = useState(Date.now);
  useEffect(() => {
    const timer = setInterval(() => setNow(Date.now()), 30_000);
    return () => clearInterval(timer);
  }, []);
  return now;
}

function NotificationRow({ item, now }: { item: NotificationItem; now: number }) {
  return (
    <li className="flex items-start gap-2 py-2.5 pr-2 pl-3">
      <KindIcon kind={item.kind} />
      <div className="min-w-0 flex-1">
        <div className="flex items-start gap-2">
          <div className="min-w-0 flex-1 text-[13px] font-semibold break-words">{item.title}</div>
          <div className="shrink-0 text-[12px] text-ink-2">{notificationAge(item.timestamp, now)}</div>
        </div>
        <div className="text-[12px] break-all text-ink-2">{item.content}</div>
        {item.links.map((link) => (
          <LinkText key={link.url} link={link} />
        ))}
      </div>
      <button
        type="button"
        aria-label="Dismiss"
        title="Dismiss"
        className="shrink-0 rounded-control p-1 text-ink hover:bg-canvas"
        onClick={() => notifications.dismiss(item.id)}
      >
        <CloseIcon size={14} />
      </button>
    </li>
  );
}

function NotificationPanel() {
  const { history } = useNotifications();
  const now = useNow();
  return (
    <div className="flex flex-col">
      <div className="flex h-10 items-center gap-2 pr-2 pl-3">
        <h2 className="min-w-0 flex-1 text-[13px] font-semibold">Notifications</h2>
        {history.length > 0 && (
          <button
            type="button"
            className="h-7 rounded-control px-2 text-[13px] font-semibold text-ink hover:bg-canvas"
            onClick={() => notifications.clearAll()}
          >
            Clear all
          </button>
        )}
      </div>
      <div className="h-px bg-line" />
      {history.length === 0 ? (
        <div className="py-6 text-center text-[12px] text-ink-2">No notifications</div>
      ) : (
        <ul className="max-h-[min(360px,calc(100dvh-100px))] divide-y divide-line overflow-y-auto">
          {history.map((item) => (
            <NotificationRow key={item.id} item={item} now={now} />
          ))}
        </ul>
      )}
    </div>
  );
}

/** The bell in the top bar. It opens the notification history. */
export function NotificationBell() {
  return (
    <Popover
      role="dialog"
      panelClassName="w-[min(380px,calc(100vw-24px))] overflow-hidden"
      trigger={(toggle) => (
        <button
          type="button"
          aria-label="Notifications"
          title="Notifications"
          className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full bg-surface text-ink hover:bg-surface/80"
          onClick={toggle}
        >
          <BellIcon size={18} />
        </button>
      )}
    >
      {() => <NotificationPanel />}
    </Popover>
  );
}

/** The newest notifications at the top right. Each closes after a few seconds. */
export function NotificationToasts() {
  const { toasts } = useNotifications();
  if (toasts.length === 0) {
    return null;
  }
  return (
    <div className="pointer-events-none fixed top-3 right-3 left-3 z-50 flex flex-col items-end gap-2 sm:top-6 sm:right-6 sm:left-auto">
      {toasts.map((item) => (
        <div
          key={item.id}
          role="status"
          className="pointer-events-auto flex w-full max-w-[380px] items-start gap-2 rounded-card border border-line bg-surface p-4 shadow-[0_2px_8px_rgba(0,0,0,0.12)] sm:w-auto"
        >
          <KindIcon kind={item.kind} />
          <div className="min-w-0 flex-1">
            <div className="text-[13px] break-words">{item.title}</div>
            <div className="text-[12px] break-all">{item.content}</div>
            {item.links.map((link) => (
              <LinkText key={link.url} link={link} />
            ))}
          </div>
          <button
            type="button"
            aria-label="Close"
            className="-mt-1 -mr-1 shrink-0 rounded-control p-1 text-ink hover:bg-canvas"
            onClick={() => notifications.closeToast(item.id)}
          >
            <CloseIcon size={14} />
          </button>
        </div>
      ))}
    </div>
  );
}
