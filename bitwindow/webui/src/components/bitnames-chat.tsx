'use client';

import { type ReactNode, type RefObject, useEffect, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Field } from '@/components/modern/field';
import { Icon } from '@/components/modern/icon';
import { Columns, Panel } from '@/components/modern/page';
import { Button, Card, CardError, FormError, IconCircle, PageHead, RoundButton, Row, SkeletonRows } from '@/components/modern/parts';
import { cx } from '@/components/ui';
import { useAppRouter } from '@/lib/app-router';
import { bitnamesPath } from '@/lib/bitnames';
import {
  byDay,
  type Chat,
  type ChatMessage,
  chatsOf,
  coversPostage,
  markRead,
  paymentsPeer,
  type RecipientCheck,
  readTimes,
  recipientCheck,
  rowTimeText,
  showSats,
  timeText,
} from '@/lib/bitnames-chat';
import { type Nickname, nicknamesOf, useInbox, useSendMessage } from '@/lib/bitnames-chat-queries';
import { depositMature, depositWaitText } from '@/lib/bitnames-pay';
import { bitnamesFeeSats, nameHashHex, useBitName, useYourNames } from '@/lib/bitnames-queries';
import { groupThousands } from '@/lib/format';
import { usePhone } from '@/lib/phone';
import { useNetwork } from '@/lib/queries';

const sats = (n: bigint) => `${groupThousands(n)} sats`;

const now = () => Math.floor(Date.now() / 1000);

function parseSats(text: string): bigint | null {
  const digits = text.replace(/[\s,]/g, '');
  return /^\d+$/.test(digits) ? BigInt(digits) : null;
}

function useDebounced<T>(value: T, ms = 300): T {
  const [shown, setShown] = useState(value);
  useEffect(() => {
    const timer = setTimeout(() => setShown(value), ms);
    return () => clearTimeout(timer);
  }, [value, ms]);
  return shown;
}

/** The chain record of a nickname: unset while it loads, null when nobody holds it. */
function useRecipient(name: string): { check: RecipientCheck; error: unknown } {
  const record = useBitName(name === '' ? '' : nameHashHex(name));
  const loaded = record.data === undefined ? undefined : (record.data.bitname ?? null);
  return { check: recipientCheck(name, loaded), error: record.error };
}

function recipientError(check: RecipientCheck): string | null {
  switch (check.kind) {
    case 'notFound':
      return `Nickname ${check.name} not found.`;
    case 'noPostage':
      return `No postage set, so ${check.name} cannot receive messages.`;
    case 'noKey':
      return `No encryption key set, so ${check.name} cannot receive private messages.`;
    default:
      return null;
  }
}

/** A message that failed to send, and what Try again sends. */
interface Failed {
  message: ChatMessage;
  to: Extract<RecipientCheck, { kind: 'ok' }>;
}

/** Messages: the chats of the wallet, and the open chat beside them, or over the page on a phone. */
export function MessagesPage({ peer }: { peer: string | null }) {
  const router = useAppRouter();
  const yours = useYourNames();
  const nicknames = nicknamesOf(yours.data);
  const inbox = useInbox(nicknames);
  const [newMessage, setNewMessage] = useState(false);
  const [failed, setFailed] = useState<Failed[]>([]);
  const [reads, setReads] = useState<Record<string, number>>(() => (typeof window === 'undefined' ? {} : readTimes(window.localStorage)));
  const messages = [...(inbox.data ?? []), ...failed.map((f) => f.message)];
  const chats = chatsOf(messages, (p) => (p === peer ? Number.POSITIVE_INFINITY : (reads[p] ?? 0)));
  const openChat = (p: string | null) => router.push(bitnamesPath({ kind: 'messages', peer: p }));

  const chatMessages = peer === null ? [] : (chats.find((c) => c.peer === peer)?.messages ?? []);
  useEffect(() => {
    if (peer === null) {
      return;
    }
    const mark = () => {
      markRead(window.localStorage, peer, now());
      setReads(readTimes(window.localStorage));
    };
    mark();
    return mark;
  }, [peer]);

  let body: ReactNode;
  if (yours.isPending) {
    body = (
      <Card>
        <SkeletonRows label="Waiting for BitNames" />
      </Card>
    );
  } else if (nicknames.length === 0) {
    body = (
      <EmptyCard
        title="No nickname yet"
        body="You need a nickname to receive private messages."
        button="Claim your nickname"
        onClick={() => router.push(bitnamesPath({ kind: 'home', find: true }))}
      />
    );
  } else if (inbox.isPending) {
    body = (
      <Card>
        <SkeletonRows label="Waiting for messages" />
      </Card>
    );
  } else if (chats.length === 0 && !inbox.error) {
    body = (
      <EmptyCard
        title="No messages yet"
        body="Private messages sent to your nickname appear here."
        button="New message"
        onClick={() => setNewMessage(true)}
      />
    );
  } else {
    body = (
      <Card className="py-3">
        <CardError error={inbox.error ? errorText(inbox.error) : null} />
        {chats.map((c) => (
          <ChatRow key={c.peer} chat={c} selected={c.peer === peer} onClick={() => openChat(c.peer)} />
        ))}
      </Card>
    );
  }

  const from = nicknames[0];
  let panel: ReactNode = null;
  if (newMessage && from) {
    panel = (
      <NewMessagePanel
        from={from}
        onClose={() => setNewMessage(false)}
        onSent={(to) => {
          setNewMessage(false);
          openChat(to);
        }}
        onFailed={(f) => {
          setFailed((all) => [...all, f]);
          setNewMessage(false);
          openChat(f.message.peer);
        }}
      />
    );
  } else if (peer === paymentsPeer && from) {
    panel = <PaymentsPanel messages={chatMessages} onClose={() => openChat(null)} />;
  } else if (peer !== null && from) {
    panel = (
      <ChatPanel
        key={peer}
        peer={peer}
        from={from}
        messages={chatMessages}
        onClose={() => openChat(null)}
        onFailed={(f) => setFailed((all) => [...all, f])}
        onRetry={(key) => setFailed((all) => all.filter((f) => f.message.key !== key))}
        failed={failed}
      />
    );
  }

  return (
    <Columns panel={panel} phonePage={peer !== null && !newMessage} fillPanel={peer !== null && !newMessage}>
      <div className="flex flex-col gap-4">
        <PageHead
          title="Messages"
          onBack={() => router.push(bitnamesPath({ kind: 'home', find: false }))}
          actions={nicknames.length > 0 ? <RoundButton icon="iconPen" label="New message" onClick={() => setNewMessage(true)} /> : undefined}
        />
        {body}
      </div>
    </Columns>
  );
}

function EmptyCard({
  title,
  body,
  button,
  onClick,
  loading = false,
  error = null,
}: {
  title: string;
  body: string;
  button: string;
  onClick: () => void;
  loading?: boolean;
  error?: string | null;
}) {
  return (
    <Card>
      <div className="flex flex-col items-center gap-3 py-4 text-center">
        <IconCircle icon="messageCircle" size={56} />
        <h2 className="text-[24px] leading-[1.25] font-medium">{title}</h2>
        <p className="text-[16px] leading-[1.35] text-ink-2">{body}</p>
        <div className="w-full pt-3">
          <FormError error={error} />
          <Button label={button} loading={loading} onClick={onClick} />
        </div>
      </div>
    </Card>
  );
}

function usePaymentsTitle() {
  return `${useNetwork().ticker.name} payments`;
}

function ChatRow({ chat, selected, onClick }: { chat: Chat; selected: boolean; onClick: () => void }) {
  const last = chat.last;
  const unread = chat.unread > 0;
  const paymentsTitle = usePaymentsTitle();
  const payments = chat.peer === paymentsPeer;
  return (
    <div className={cx('rounded-[14px]', selected && 'bg-canvas')}>
      <Row
        leading={<IconCircle icon={payments ? 'layers' : 'atSign'} />}
        title={payments ? paymentsTitle : chat.peer}
        subtitleLines={1}
        subtitle={
          <span className="flex items-center gap-1.5">
            {last.state === 'waiting' && <Icon name="clock" size={14} className="shrink-0" />}
            {last.state === 'failed' && <Icon name="circleAlert" size={14} className="shrink-0 text-negative" />}
            <span className="truncate">{payments ? 'Payment received' : last.text}</span>
          </span>
        }
        trailing={
          <span className="flex flex-col items-end gap-1.5 self-start">
            <span className={cx('text-[14px] leading-[1.25]', unread ? 'text-accent' : 'text-ink-2')}>{rowTimeText(last.time, now())}</span>
            {unread && (
              <span className="flex h-6 min-w-6 items-center justify-center rounded-full bg-accent px-1.5 text-[13px] leading-none font-medium text-white">
                {chat.unread}
              </span>
            )}
          </span>
        }
        onClick={onClick}
        dim={false}
      />
    </div>
  );
}

/** One chat: the messages by day, and the composer. */
function ChatPanel({
  peer,
  from,
  messages,
  failed,
  onClose,
  onFailed,
  onRetry,
}: {
  peer: string;
  from: Nickname;
  messages: ChatMessage[];
  failed: Failed[];
  onClose: () => void;
  onFailed: (f: Failed) => void;
  onRetry: (key: string) => void;
}) {
  const phone = usePhone();
  const section = useRef<HTMLElement>(null);
  useKeyboardFit(section, phone);
  const { check, error } = useRecipient(peer);
  const send = useSendMessage();
  const postage = check.kind === 'ok' ? check.postage : undefined;
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onClose();
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [onClose]);
  const retry = (f: Failed) => {
    onRetry(f.message.key);
    sendMessage(send, from, f.to, f.message.text, f.message.sats, onFailed);
  };
  return (
    <section ref={section} aria-label={peer} className="flex min-h-0 flex-1 flex-col overflow-hidden bg-surface sm:rounded-[20px]">
      <div className="flex shrink-0 items-center gap-3 px-5 py-4">
        <RoundButton icon={phone ? 'arrowLeft' : 'x'} label={phone ? 'Back' : 'Close'} iconSize={16} onCard onClick={onClose} />
        <IconCircle icon="atSign" size={36} />
        <h2 className="min-w-0 flex-1 truncate text-[18px] leading-[1.25] font-medium">{peer}</h2>
      </div>
      <div className="flex min-h-0 flex-1 flex-col-reverse overflow-y-auto px-5">
        <div className="flex flex-col gap-2 pb-4">
          {byDay(messages, now()).map((d) => (
            <div key={d.day} className="flex flex-col gap-2">
              <span className="mx-auto my-2 rounded-full bg-chip px-3 py-1 text-[14px] leading-[1.25] text-ink-2">{d.day}</span>
              {d.messages.map((m) => {
                const f = m.state === 'failed' ? failed.find((x) => x.message.key === m.key) : undefined;
                return <Bubble key={m.key} m={m} postage={m.mine ? postage : from.postage} onRetry={f ? () => retry(f) : null} />;
              })}
            </div>
          ))}
        </div>
      </div>
      <div className="shrink-0 px-5 pb-5">
        <Composer
          check={check}
          notice={send.error ? errorText(send.error) : (recipientError(check) ?? (error ? errorText(error) : null))}
          busy={send.isPending}
          onSend={(to, text, amount) => sendMessage(send, from, to, text, amount, onFailed)}
        />
      </div>
    </section>
  );
}

/** The L1 deposits to the wallet nicknames: amounts only, with no reply. */
function PaymentsPanel({ messages, onClose }: { messages: ChatMessage[]; onClose: () => void }) {
  const phone = usePhone();
  const title = usePaymentsTitle();
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onClose();
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [onClose]);
  return (
    <section aria-label={title} className="flex min-h-0 flex-1 flex-col overflow-hidden bg-surface sm:rounded-[20px]">
      <div className="flex shrink-0 items-center gap-3 px-5 py-4">
        <RoundButton icon={phone ? 'arrowLeft' : 'x'} label={phone ? 'Back' : 'Close'} iconSize={16} onCard onClick={onClose} />
        <IconCircle icon="layers" size={36} />
        <h2 className="min-w-0 flex-1 truncate text-[18px] leading-[1.25] font-medium">{title}</h2>
      </div>
      <div className="flex min-h-0 flex-1 flex-col-reverse overflow-y-auto px-5">
        <div className="flex flex-col gap-2 pb-4">
          {byDay(messages, now()).map((d) => (
            <div key={d.day} className="flex flex-col gap-2">
              <span className="mx-auto my-2 rounded-full bg-chip px-3 py-1 text-[14px] leading-[1.25] text-ink-2">{d.day}</span>
              {d.messages.map((m) => (
                <PaymentBubble key={m.key} m={m} />
              ))}
            </div>
          ))}
        </div>
      </div>
      <p className="shrink-0 px-5 pb-5 text-center text-[14px] leading-[1.35] text-ink-2">You cannot reply because the payer is unknown.</p>
    </section>
  );
}

function PaymentBubble({ m }: { m: ChatMessage }) {
  const blocks = m.payment?.blocks ?? 0;
  return (
    <div className="flex max-w-[85%] flex-col gap-1 self-start rounded-[20px] rounded-bl-[6px] bg-sunken px-4 py-3 text-ink">
      <span className="flex items-center gap-2 text-[18px] leading-[1.25] font-medium">
        <Icon name="coins" size={18} className="shrink-0" />
        {sats(m.sats)}
      </span>
      <span className="flex items-center gap-1.5 text-[14px] leading-[1.25] text-ink-2">
        <Icon name={depositMature(blocks) ? 'check' : 'clock'} size={14} className="shrink-0" />
        {depositMature(blocks) ? 'Ready to spend' : depositWaitText(blocks)}
      </span>
      <span className="text-right text-[13px] leading-[1.25] text-ink-2">{timeText(m.time)}</span>
    </div>
  );
}

/** Keeps the panel of `section` above the phone keyboard: the panel follows the visual viewport while the keyboard covers the page. */
function useKeyboardFit(section: RefObject<HTMLElement | null>, enabled: boolean) {
  useEffect(() => {
    const viewport = window.visualViewport;
    const panel = section.current?.closest('aside');
    if (!enabled || !viewport || !panel) {
      return;
    }
    const fitPanel = () => {
      const covered = viewport.height < window.innerHeight - 1;
      panel.style.top = covered ? `${viewport.offsetTop}px` : '';
      panel.style.bottom = covered ? 'auto' : '';
      panel.style.height = covered ? `${viewport.height}px` : '';
    };
    fitPanel();
    viewport.addEventListener('resize', fitPanel);
    viewport.addEventListener('scroll', fitPanel);
    return () => {
      viewport.removeEventListener('resize', fitPanel);
      viewport.removeEventListener('scroll', fitPanel);
      panel.style.top = '';
      panel.style.bottom = '';
      panel.style.height = '';
    };
  }, [section, enabled]);
}

function sendMessage(
  send: ReturnType<typeof useSendMessage>,
  from: Nickname,
  to: Extract<RecipientCheck, { kind: 'ok' }>,
  text: string,
  amountSats: bigint,
  onFailed: (f: Failed) => void,
  onSent?: () => void,
) {
  send.mutate(
    {
      from: { name: from.name, nameHash: from.nameHash },
      to: { name: to.name, nameHash: nameHashHex(to.name), owner: to.owner, encryptionKey: to.encryptionKey },
      text,
      amountSats,
    },
    {
      onSuccess: onSent,
      onError: () =>
        onFailed({
          message: { key: `failed-${crypto.randomUUID()}`, peer: to.name, mine: true, text, sats: amountSats, time: now(), state: 'failed' },
          to,
        }),
    },
  );
}

function Bubble({ m, postage, onRetry }: { m: ChatMessage; postage: bigint | undefined; onRetry: (() => void) | null }) {
  return (
    <div className={cx('flex flex-col gap-1.5', m.mine ? 'items-end' : 'items-start')}>
      <div className="flex max-w-[85%] items-center gap-3">
        {m.state === 'failed' && <Icon name="circleAlert" size={22} className="shrink-0 text-negative" />}
        <div
          className={cx(
            'flex min-w-0 flex-col gap-1 rounded-[20px] px-4 py-3',
            m.mine ? 'rounded-br-[6px] bg-ink text-surface' : 'rounded-bl-[6px] bg-sunken text-ink',
          )}
        >
          {showSats(m.sats, postage) && (
            <span className="flex items-center gap-2 text-[18px] leading-[1.25] font-medium">
              <Icon name="coins" size={18} className="shrink-0" />
              {sats(m.sats)}
            </span>
          )}
          <span className="text-[16px] leading-[1.35] break-words whitespace-pre-wrap">{m.text}</span>
          <span className={cx('flex items-center justify-end gap-1.5 text-[13px] leading-[1.25]', m.mine ? 'text-line' : 'text-ink-2')}>
            {timeText(m.time)}
            {m.state === 'sent' && <Icon name="check" size={14} />}
            {m.state === 'waiting' && <Icon name="clock" size={14} />}
          </span>
        </div>
      </div>
      {m.state === 'failed' && (
        <div className="flex items-center gap-4 text-[14px] leading-[1.25]">
          <span className="text-negative">Failed to send</span>
          {onRetry && (
            <button type="button" className="font-medium text-ink" onClick={onRetry}>
              Try again
            </button>
          )}
        </div>
      )}
    </div>
  );
}

/** The message field, the sats button, the send button, and the postage line. */
function Composer({
  check,
  notice,
  busy,
  onSend,
}: {
  check: RecipientCheck;
  /** Why the message cannot go, above the field. */
  notice: string | null;
  busy: boolean;
  onSend: (to: Extract<RecipientCheck, { kind: 'ok' }>, text: string, amountSats: bigint) => void;
}) {
  const [text, setText] = useState('');
  const [addSats, setAddSats] = useState(false);
  const [amount, setAmount] = useState('');
  const postage = check.kind === 'ok' ? check.postage : undefined;
  const amountSats = addSats ? parseSats(amount) : (postage ?? null);
  const low = addSats && postage !== undefined && amountSats !== null && !coversPostage(amountSats, postage);
  const canSend =
    check.kind === 'ok' && !busy && text.trim() !== '' && amountSats !== null && postage !== undefined && coversPostage(amountSats, postage);
  const submit = () => {
    if (!canSend || check.kind !== 'ok' || amountSats === null) {
      return;
    }
    onSend(check, text.trim(), amountSats);
    setText('');
    setAmount('');
    setAddSats(false);
  };
  const minText = postage === undefined ? undefined : `Must be at least ${groupThousands(postage)} sats to cover postage.`;
  return (
    <div className="flex flex-col gap-3">
      {addSats && (
        <Field
          label="Amount"
          value={amount}
          onChange={setAmount}
          inputMode="numeric"
          autoFocus
          detail={minText}
          error={low ? (minText ?? null) : null}
        />
      )}
      <FormError error={notice} />
      <form
        className="flex items-center gap-2"
        onSubmit={(e) => {
          e.preventDefault();
          submit();
        }}
      >
        <RoundButton icon="coins" label="Amount" onCard tone={addSats ? 'accent' : undefined} onClick={() => setAddSats((v) => !v)} />
        <input
          aria-label="Message"
          value={text}
          onChange={(e) => setText(e.target.value)}
          placeholder="Write a message"
          disabled={busy}
          className="h-11 min-w-0 flex-1 rounded-full bg-canvas px-5 text-[16px] leading-[1.35] text-ink outline-none placeholder:text-ink-2 disabled:opacity-45"
        />
        <RoundButton icon="arrowUp" label="Send" tone="ink" onClick={canSend ? submit : null} />
      </form>
      {postage !== undefined && (
        <p className="text-[14px] leading-[1.25] text-ink-2">{`Postage ${groupThousands(postage)} sats, network fee ${groupThousands(bitnamesFeeSats)} sats`}</p>
      )}
    </div>
  );
}

/** New message: a To field, then the composer for the first message. */
function NewMessagePanel({
  from,
  onClose,
  onSent,
  onFailed,
}: {
  from: Nickname;
  onClose: () => void;
  onSent: (to: string) => void;
  onFailed: (f: Failed) => void;
}) {
  const [to, setTo] = useState('');
  const name = useDebounced(to.trim());
  const settled = name === to.trim();
  const { check: loaded, error } = useRecipient(name);
  const check: RecipientCheck = settled ? loaded : { kind: 'waiting' };
  const send = useSendMessage();
  const ok = check.kind === 'ok';
  return (
    <Panel
      title="New message"
      onClose={onClose}
      busy={send.isPending}
      footer={
        <Composer
          check={check}
          notice={send.error ? errorText(send.error) : null}
          busy={send.isPending}
          onSend={(c, text, amount) => sendMessage(send, from, c, text, amount, onFailed, () => onSent(c.name))}
        />
      }
    >
      <div className="flex min-h-full flex-1 flex-col gap-4">
        <Field
          label="To"
          value={to}
          onChange={setTo}
          autoFocus
          trailing={
            ok ? (
              <Icon name="circleCheck" size={22} className="shrink-0 text-positive" />
            ) : recipientError(check) ? (
              <Icon name="circleAlert" size={22} className="shrink-0 text-negative" />
            ) : undefined
          }
          detail={ok ? `Nickname found, ${groupThousands(check.postage)} sats postage.` : undefined}
          error={recipientError(check) ?? (error ? errorText(error) : null)}
        />
      </div>
    </Panel>
  );
}
