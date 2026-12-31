import { create } from '@bufbuild/protobuf';
import { TimestampSchema } from '@bufbuild/protobuf/wkt';
import { createRouterTransport } from '@connectrpc/connect';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { NotificationBell, NotificationToasts, useNotificationStream } from '@/components/notifications';
import {
  NotificationService,
  SidechainWithdrawalEventSchema,
  SystemEvent_Type,
  SystemEventSchema,
  TimestampEvent_Type,
  TimestampEventSchema,
  TransactionEvent_Type,
  TransactionEventSchema,
  type WatchResponse,
  WatchResponseSchema,
} from '@/gen/notification/v1/notification_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import {
  createNotificationStore,
  historyKey,
  notificationAge,
  notificationFromEvent,
  notifications,
  toastMs,
} from '@/lib/notifications';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(() => {
  cleanup();
  act(() => {
    notifications.clearAll();
    for (const toast of notifications.snapshot().toasts) {
      notifications.closeToast(toast.id);
    }
  });
  vi.useRealTimers();
});

function memoryStorage() {
  const values = new Map<string, string>();
  return {
    getItem: (key: string) => values.get(key) ?? null,
    setItem: (key: string, value: string) => void values.set(key, value),
  };
}

const txid = 'a'.repeat(64);
const txUrl = (id: string) => `https://explorer.test/tx/${id}`;

const txEvent = (type: TransactionEvent_Type, amountSats = 150_000_000n, id = txid) =>
  create(WatchResponseSchema, {
    event: { case: 'transaction', value: create(TransactionEventSchema, { type, txid: id, amountSats }) },
  });
const timestampEvent = (type: TimestampEvent_Type) =>
  create(WatchResponseSchema, {
    event: { case: 'timestampEvent', value: create(TimestampEventSchema, { type, filename: 'deed.pdf' }) },
  });
const systemEvent = (type: SystemEvent_Type, message = 'drivechaind is up') =>
  create(WatchResponseSchema, { event: { case: 'system', value: create(SystemEventSchema, { type, message }) } });

describe('notification store', () => {
  it('adds the newest item first and shows it as a toast', () => {
    const store = createNotificationStore(() => null, () => 1000);
    store.add({ title: 'One', content: 'a', kind: 'info' });
    store.add({ title: 'Two', content: 'b', kind: 'success' });
    expect(store.snapshot().history.map((n) => n.title)).toEqual(['Two', 'One']);
    expect(store.snapshot().toasts.map((n) => n.title)).toEqual(['Two', 'One']);
    expect(new Set(store.snapshot().history.map((n) => n.id)).size).toBe(2);
  });

  it('adds nothing for an id that is in the history', () => {
    const store = createNotificationStore(() => null);
    store.add({ id: 'block-1', title: 'Block', content: 'a', kind: 'success' });
    store.add({ id: 'block-1', title: 'Block', content: 'a', kind: 'success' });
    expect(store.snapshot().history).toHaveLength(1);
  });

  it('shows at most three toasts and closes each after five seconds', () => {
    vi.useFakeTimers();
    const store = createNotificationStore(() => null);
    for (const title of ['1', '2', '3', '4']) {
      store.add({ title, content: '', kind: 'info' });
    }
    expect(store.snapshot().toasts.map((n) => n.title)).toEqual(['4', '3', '2']);
    vi.advanceTimersByTime(toastMs);
    expect(store.snapshot().toasts).toEqual([]);
    expect(store.snapshot().history).toHaveLength(4);
  });

  it('removes one item, and clear all removes every item', () => {
    const store = createNotificationStore(() => null);
    store.add({ id: 'a', title: 'A', content: '', kind: 'info' });
    store.add({ id: 'b', title: 'B', content: '', kind: 'info' });
    store.dismiss('a');
    expect(store.snapshot().history.map((n) => n.id)).toEqual(['b']);
    store.clearAll();
    expect(store.snapshot().history).toEqual([]);
  });

  it('keeps the history in storage over a reload, but not the toasts', () => {
    const storage = memoryStorage();
    const first = createNotificationStore(() => storage, () => 42);
    first.add({ id: 'x', title: 'Kept', content: 'c', kind: 'error', links: [{ text: 'View transaction', url: 'u' }] });
    const second = createNotificationStore(() => storage);
    expect(second.snapshot().history).toEqual([
      { id: 'x', title: 'Kept', content: 'c', kind: 'error', timestamp: 42, links: [{ text: 'View transaction', url: 'u' }] },
    ]);
    expect(second.snapshot().toasts).toEqual([]);
    second.clearAll();
    expect(JSON.parse(storage.getItem(historyKey) ?? '')).toEqual([]);
  });

  it('takes the history that another tab wrote before it writes its own', () => {
    const storage = memoryStorage();
    const a = createNotificationStore(() => storage);
    const b = createNotificationStore(() => storage);
    b.snapshot();
    a.add({ id: 'from-a', title: 'A', content: '', kind: 'info' });
    b.reload();
    b.add({ id: 'from-b', title: 'B', content: '', kind: 'info' });
    expect(JSON.parse(storage.getItem(historyKey) ?? '').map((n: { id: string }) => n.id)).toEqual(['from-b', 'from-a']);
    a.reload();
    a.add({ id: 'from-b', title: 'B', content: '', kind: 'info' });
    expect(a.snapshot().history.map((n) => n.id)).toEqual(['from-b', 'from-a']);
  });

  it('tells the people listening about each change', () => {
    const store = createNotificationStore(() => null);
    const listener = vi.fn();
    const stop = store.subscribe(listener);
    store.add({ title: 'A', content: '', kind: 'info' });
    stop();
    store.clearAll();
    expect(listener).toHaveBeenCalledTimes(1);
  });
});

describe('notificationAge', () => {
  it('shows "just now" under one minute, else a compact age', () => {
    expect(notificationAge(0, 59_000)).toBe('just now');
    expect(notificationAge(0, 90_000)).toBe('1m30s ago');
    expect(notificationAge(0, 3 * 3600_000)).toBe('3h ago');
  });
});

describe('notificationFromEvent', () => {
  it('maps the transaction events with a link to the transaction', () => {
    expect(notificationFromEvent(txEvent(TransactionEvent_Type.RECEIVED), 'BTC', txUrl)).toMatchObject({
      title: 'Transaction Received',
      content: 'Received 1.50000000 BTC',
      kind: 'info',
      links: [{ text: 'View transaction', url: `https://explorer.test/tx/${txid}` }],
    });
    expect(notificationFromEvent(txEvent(TransactionEvent_Type.SENT, 2500n), 'ECX', txUrl)?.content).toBe('Sent 0.00002500 ECX');
    expect(notificationFromEvent(txEvent(TransactionEvent_Type.CONFIRMED), 'BTC', txUrl)).toMatchObject({
      title: 'Transaction Confirmed',
      content: 'Transaction aaaaaaaa...aaaaaaaa confirmed',
    });
    expect(notificationFromEvent(txEvent(TransactionEvent_Type.CONFIRMED, 0n, 'short'), 'BTC', txUrl)?.content).toBe(
      'Transaction short confirmed',
    );
  });

  it('gives a transaction no link while the explorer is unknown or the txid is empty', () => {
    expect(notificationFromEvent(txEvent(TransactionEvent_Type.RECEIVED), 'BTC', undefined)?.links).toEqual([]);
    expect(notificationFromEvent(txEvent(TransactionEvent_Type.RECEIVED, 1n, ''), 'BTC', txUrl)?.links).toEqual([]);
  });

  it('maps the timestamp events', () => {
    expect(notificationFromEvent(timestampEvent(TimestampEvent_Type.CREATED), 'BTC', txUrl)).toMatchObject({
      title: 'Timestamp Created',
      content: 'File "deed.pdf" timestamped',
      kind: 'success',
    });
    expect(notificationFromEvent(timestampEvent(TimestampEvent_Type.CONFIRMED), 'BTC', txUrl)).toMatchObject({
      title: 'Timestamp Confirmed',
      content: 'Timestamp for "deed.pdf" confirmed',
      kind: 'success',
    });
  });

  it('maps the system events with the message of the server', () => {
    const cases: [SystemEvent_Type, string, string][] = [
      [SystemEvent_Type.SERVICE_CONNECTED, 'Service Connected', 'success'],
      [SystemEvent_Type.SERVICE_DISCONNECTED, 'Service Disconnected', 'error'],
      [SystemEvent_Type.SYNC_COMPLETED, 'Sync Completed', 'success'],
      [SystemEvent_Type.BLOCK_FOUND, 'Block Found', 'success'],
      [SystemEvent_Type.DEPOSIT_DROPPED, 'Deposit Dropped', 'error'],
      [SystemEvent_Type.UNSPECIFIED, 'System Event', 'info'],
    ];
    for (const [type, title, kind] of cases) {
      expect(notificationFromEvent(systemEvent(type), 'BTC', txUrl)).toMatchObject({ title, content: 'drivechaind is up', kind });
    }
  });

  it('gives the same event the same id, so two tabs add it one time', () => {
    const at = create(TimestampSchema, { seconds: 1_797_000_000n, nanos: 5 });
    const one = create(WatchResponseSchema, { ...txEvent(TransactionEvent_Type.SENT), timestamp: at });
    const two = create(WatchResponseSchema, { ...txEvent(TransactionEvent_Type.SENT), timestamp: at });
    const later = create(WatchResponseSchema, { ...txEvent(TransactionEvent_Type.SENT), timestamp: create(TimestampSchema, { seconds: 1_797_000_000n, nanos: 6 }) });
    const id = notificationFromEvent(one, 'BTC', txUrl)?.id;
    expect(id).toBeTruthy();
    expect(notificationFromEvent(two, 'BTC', txUrl)?.id).toBe(id);
    expect(notificationFromEvent(later, 'BTC', txUrl)?.id).not.toBe(id);
    expect(notificationFromEvent(txEvent(TransactionEvent_Type.CONFIRMED), 'BTC', txUrl)?.id).not.toBe(
      notificationFromEvent(txEvent(TransactionEvent_Type.SENT), 'BTC', txUrl)?.id,
    );
  });

  it('shows nothing for an unknown type, a sidechain withdrawal or an empty event', () => {
    expect(notificationFromEvent(txEvent(TransactionEvent_Type.UNSPECIFIED), 'BTC', txUrl)).toBeNull();
    expect(notificationFromEvent(timestampEvent(TimestampEvent_Type.UNSPECIFIED), 'BTC', txUrl)).toBeNull();
    const withdrawal = create(WatchResponseSchema, {
      event: { case: 'sidechainWithdrawal', value: create(SidechainWithdrawalEventSchema, {}) },
    });
    expect(notificationFromEvent(withdrawal, 'BTC', txUrl)).toBeNull();
    expect(notificationFromEvent(create(WatchResponseSchema, {}), 'BTC', txUrl)).toBeNull();
  });
});

function Stream() {
  useNotificationStream();
  return null;
}

function renderBell(watch: () => AsyncIterable<WatchResponse>) {
  const transport = createRouterTransport(({ service }) => {
    service(NotificationService, { watch });
    service(OrchestratorService, {
      getDatadirNetwork: () => ({ selectedId: 'regtest', selectedName: 'Regtest' }),
    });
    service(BitcoinConfService, {
      listNetworks: () => ({ networks: [{ network: 'regtest', isCurrent: true, explorerHost: 'explorer.test' }] }),
    });
  });
  return render(
    <RpcProvider transport={transport} bitwindowdTransport={transport}>
      <Stream />
      <NotificationBell />
      <NotificationToasts />
    </RpcProvider>,
  );
}

async function* never(): AsyncIterable<WatchResponse> {
  await new Promise(() => {});
}

describe('NotificationBell', () => {
  it('shows the empty state with no "Clear all"', () => {
    renderBell(never);
    fireEvent.click(screen.getByRole('button', { name: 'Notifications' }));
    const panel = screen.getByRole('dialog');
    expect(within(panel).getByText('Notifications')).toBeTruthy();
    expect(within(panel).getByText('No notifications')).toBeTruthy();
    expect(within(panel).queryByRole('button', { name: 'Clear all' })).toBeNull();
  });

  it('lists the history, removes one item and clears all', () => {
    renderBell(never);
    act(() => {
      notifications.add({ id: 'a', title: 'First', content: 'one', kind: 'info' });
      notifications.add({
        id: 'b',
        title: 'Second',
        content: 'two',
        kind: 'success',
        links: [{ text: 'View transaction', url: 'https://explorer.test/tx/b' }],
      });
    });
    fireEvent.click(screen.getByRole('button', { name: 'Notifications' }));
    const panel = screen.getByRole('dialog');
    const rows = within(panel).getAllByRole('listitem');
    expect(rows.map((r) => within(r).getByText(/First|Second/).textContent)).toEqual(['Second', 'First']);
    expect(within(rows[0]).getByText('just now')).toBeTruthy();
    const link = within(rows[0]).getByRole('link', { name: 'View transaction' });
    expect(link.getAttribute('href')).toBe('https://explorer.test/tx/b');
    expect(link.getAttribute('target')).toBe('_blank');

    fireEvent.click(within(rows[1]).getByRole('button', { name: 'Dismiss' }));
    expect(within(panel).queryByText('First')).toBeNull();
    fireEvent.click(within(panel).getByRole('button', { name: 'Clear all' }));
    expect(within(panel).getByText('No notifications')).toBeTruthy();
  });

  it('takes the history from a storage event of another tab', () => {
    renderBell(never);
    fireEvent.click(screen.getByRole('button', { name: 'Notifications' }));
    const item = { id: 'other', title: 'Other tab', content: '', kind: 'info', timestamp: Date.now(), links: [] };
    localStorage.setItem(historyKey, JSON.stringify([item]));
    act(() => window.dispatchEvent(new StorageEvent('storage', { key: historyKey })));
    expect(within(screen.getByRole('dialog')).getByText('Other tab')).toBeTruthy();
  });

  it('closes the panel on Escape', () => {
    renderBell(never);
    fireEvent.click(screen.getByRole('button', { name: 'Notifications' }));
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(screen.queryByRole('dialog')).toBeNull();
  });
});

describe('NotificationToasts', () => {
  it('shows a toast, and its close button removes only the toast', () => {
    renderBell(never);
    act(() => notifications.add({ id: 't', title: 'Toast', content: 'body', kind: 'error' }));
    const toast = screen.getByRole('status');
    expect(within(toast).getByText('Toast')).toBeTruthy();
    fireEvent.click(within(toast).getByRole('button', { name: 'Close' }));
    expect(screen.queryByRole('status')).toBeNull();
    expect(notifications.snapshot().history).toHaveLength(1);
  });
});

describe('useNotificationStream', () => {
  it('adds each stream event, and opens the stream again after it ends', async () => {
    let opened = 0;
    renderBell(async function* () {
      opened++;
      if (opened === 1) {
        yield txEvent(TransactionEvent_Type.RECEIVED, 100_000_000n);
        return;
      }
      if (opened === 2) {
        throw new Error('the stream broke');
      }
      yield timestampEvent(TimestampEvent_Type.CREATED);
      await new Promise(() => {});
    });
    await waitFor(() => expect(notifications.snapshot().history.map((n) => n.title)).toContain('Transaction Received'));
    await waitFor(() => expect(notifications.snapshot().history.map((n) => n.title)).toContain('Timestamp Created'), {
      timeout: 4000,
    });
    expect(opened).toBe(3);
    const received = notifications.snapshot().history.find((n) => n.title === 'Transaction Received');
    expect(received?.content).toBe('Received 1.00000000 ECX');
  });
});
