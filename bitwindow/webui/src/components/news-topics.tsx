'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { FeeQuoteText, useFeeQuote, useMoney } from '@/components/news-parts';
import { Button, copyText, cx, DotsMenu, FieldLabel, InlineError, RowMenu, TextInput } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { type EstimateNewsFeeResponse, MiscService, NewsAction, type Topic } from '@/gen/misc/v1/misc_pb';
import {
  defaultTopics,
  type ImportLine,
  importFromText,
  lineError,
  parseTopicLine,
  refusedLineTexts,
  retentionDays,
  sortImport,
  type TopicImport,
  type TopicLine,
  topicDaysText,
  topicError,
  topicLineFormatError,
  topicLineText,
} from '@/lib/news';
import { overviewKeys, useNews } from '@/lib/overview-queries';
import { usePhone } from '@/lib/phone';
import { useBitwindowdClient } from '@/lib/rpc';

const tabs = ['Your Topics', 'Subscribe', 'Create Topic'] as const;

type NewTopic = { line: TopicLine; estimate: EstimateNewsFeeResponse | null; error: string | null };
type Confirm = { topics: NewTopic[]; plan: TopicImport; done: (password: { headers?: Record<string, string> } | null) => void };

/** Lists, subscribes to and creates news topics. */
export function ManageTopicsDialog({ onClose }: { onClose: () => void }) {
  const misc = useBitwindowdClient(MiscService);
  const queryClient = useQueryClient();
  const news = useNews();
  const [tab, setTab] = useState(0);
  const [notice, setNotice] = useState<string | null>(null);
  const [importError, setImportError] = useState<string | null>(null);
  const [confirm, setConfirm] = useState<Confirm | null>(null);
  const reload = () => queryClient.invalidateQueries({ queryKey: overviewKeys.topics });
  const listed = (id: string | undefined) => news.topics.find((t) => t.topic.toLowerCase() === id);
  const onChain = (id: string | undefined) => news.chainTopics.find((t) => t.topic.toLowerCase() === id);

  const estimateTopic = (line: TopicLine) =>
    misc.estimateNewsFee({ action: NewsAction.TOPIC, topicName: line.name, retentionDays: line.retentionDays });

  /** Subscribes to the free topics of plan, and creates its new topics after the user accepts the fees. */
  const runImport = async (plan: TopicImport): Promise<{ added: number; refused: { where: string; reason: string }[] } | null> => {
    let password: { headers?: Record<string, string> } | null = {};
    if (plan.toCreate.length > 0) {
      const priced = await Promise.all(
        plan.toCreate.map(({ line }) =>
          estimateTopic(line).then(
            (estimate) => ({ line, estimate, error: null }),
            (err: unknown) => ({ line, estimate: null, error: errorText(err) }),
          ),
        ),
      );
      password = await new Promise((done) => setConfirm({ topics: priced, plan, done }));
      setConfirm(null);
      if (password === null) {
        return null;
      }
    }
    const refused = [...plan.refused];
    let added = 0;
    for (const { where, topic } of plan.free) {
      try {
        await misc.setTopicSubscribed({ topic: topic.topic, subscribed: true });
        added++;
      } catch (err) {
        refused.push({ where, reason: errorText(err) });
      }
    }
    for (const { where, line } of plan.toCreate) {
      try {
        await misc.createTopic({ topic: line.topic, name: line.name, retentionDays: line.retentionDays }, password);
        added++;
      } catch (err) {
        refused.push({ where, reason: errorText(err) });
      }
    }
    await reload();
    return { added, refused };
  };

  const report = (result: { added: number; refused: { where: string; reason: string }[] }, head: string, added: string, none: string) => {
    if (result.refused.length > 0) {
      setImportError([head, ...refusedLineTexts(result.refused)].join('\n'));
    }
    if (result.added > 0) {
      setNotice(added);
    } else if (result.refused.length === 0) {
      setNotice(none);
    }
  };

  const exportTopics = async () => {
    setNotice(null);
    try {
      await copyText(news.topics.map(topicLineText).join('\n'));
      setNotice('Topics exported to clipboard');
    } catch (err) {
      setImportError(errorText(err));
    }
  };

  const importTopics = async () => {
    setImportError(null);
    setNotice(null);
    let text: string;
    try {
      text = await navigator.clipboard.readText();
    } catch (err) {
      setImportError(`Could not read the clipboard: ${(err as Error).message}`);
      return;
    }
    if (text.trim() === '') {
      setImportError('Clipboard is empty');
      return;
    }
    const result = await runImport(importFromText(text, (t) => listed(t) !== undefined, onChain));
    if (result) {
      const head = result.refused.length === 1 ? 'Failed to import 1 line.' : `Failed to import ${result.refused.length} lines.`;
      report(result, head, `Imported ${result.added} topic(s)`, 'No new topics to import');
    }
  };

  const restoreDefaults = async () => {
    setImportError(null);
    setNotice(null);
    const lines: ImportLine[] = defaultTopics.map((line) => ({ where: `${line.name} (${line.topic})`, line }));
    const result = await runImport(sortImport(lines, (t) => listed(t) !== undefined, onChain));
    if (result) {
      const head =
        result.refused.length === 1
          ? 'Failed to restore 1 default topic.'
          : `Failed to restore ${result.refused.length} default topics.`;
      report(result, head, `Restored ${result.added} default topic(s)`, 'All default topics already exist');
    }
  };

  return (
    <>
      <Dialog
        title="Manage News Subscriptions"
        subtitle="View, subscribe to, and create news topics"
        className="w-[700px]"
        onClose={onClose}
        onSubmit={() => {}}
      >
        <div className="flex items-center gap-2">
          <div role="tablist" className="flex min-w-0 rounded-card bg-sunken p-[3px]">
            {tabs.map((label, i) => (
              <button
                key={label}
                type="button"
                role="tab"
                aria-selected={tab === i}
                onClick={() => {
                  setTab(i);
                  setNotice(null);
                }}
                className={cx(
                  'flex h-[27px] items-center rounded-control px-3 text-[14px] whitespace-nowrap',
                  tab === i ? 'bg-surface font-semibold text-ink' : 'text-ink-2 hover:text-ink',
                )}
              >
                {label}
              </button>
            ))}
          </div>
          <div className="flex-1" />
          {tab === 0 && (
            <DotsMenu
              label="Your Topics menu"
              items={[
                { label: 'Export', onSelect: () => void exportTopics() },
                { label: 'Restore Defaults', onSelect: () => void restoreDefaults() },
              ]}
            />
          )}
        </div>
        <div className="flex min-h-[400px] flex-col gap-4">
          {tab === 0 && (
            <YourTopics
              topics={news.topics}
              readError={news.topicReadError}
              importError={importError}
              onImport={importTopics}
              onChanged={reload}
            />
          )}
          {tab === 1 && (
            <SubscribeTab listed={listed} onChain={onChain} estimate={estimateTopic} onChanged={reload} setNotice={setNotice} />
          )}
          {tab === 2 && <CreateTopicTab listed={listed} onChain={onChain} estimate={estimateTopic} onChanged={reload} setNotice={setNotice} />}
          {notice && <div className="text-[13px] text-ink-2">{notice}</div>}
        </div>
      </Dialog>
      {confirm && <ConfirmNewTopics confirm={confirm} />}
    </>
  );
}

function StatusText({ topic }: { topic: Topic }) {
  return (
    <span className={cx('text-[13px]', topic.confirmed ? 'text-positive' : 'text-warning')}>
      {topic.confirmed ? 'Confirmed' : 'Pending'}
    </span>
  );
}

function TopicTable({
  label,
  topics,
  empty,
  action,
}: {
  label: string;
  topics: Topic[];
  empty?: string;
  action: { label: string; run: (topic: Topic) => void };
}) {
  const phone = usePhone();
  const columns = phone
    ? 'grid grid-cols-[minmax(0,1fr)_90px_30px] items-center gap-x-3'
    : 'grid grid-cols-[minmax(0,1fr)_110px_90px_30px] items-center gap-x-3';
  return (
    <div role="table" aria-label={label} className="flex min-h-0 flex-1 flex-col overflow-auto">
      <div role="row" className={cx(columns, 'sticky top-0 h-[30px] shrink-0 border-b border-sunken bg-surface px-[10px] text-[12px] text-ink-2')}>
        <span>Name</span>
        {!phone && <span>Identifier</span>}
        <span>Status</span>
        <span />
      </div>
      {topics.length === 0 && empty && <div className="py-4 text-center text-[13px] text-ink-2">{empty}</div>}
      {topics.map((topic) => (
        <div key={topic.topic} role="row" className={cx(columns, 'h-[40px] shrink-0 border-b border-sunken px-[10px]')}>
          <span className="truncate text-[13px]" title={topic.name}>
            {topic.name}
          </span>
          {!phone && <span className="font-mono text-[13px]">{topic.topic}</span>}
          <StatusText topic={topic} />
          <RowMenu label={`${topic.name} menu`} items={[{ label: action.label, onSelect: () => action.run(topic) }]} />
        </div>
      ))}
    </div>
  );
}

function YourTopics({
  topics,
  readError,
  importError,
  onImport,
  onChanged,
}: {
  topics: Topic[];
  readError: string | null;
  importError: string | null;
  onImport: () => Promise<void>;
  onChanged: () => Promise<void>;
}) {
  const misc = useBitwindowdClient(MiscService);
  const [actionError, setActionError] = useState<string | null>(null);
  const [importing, setImporting] = useState(false);
  const leave = async (topic: Topic) => {
    setActionError(null);
    try {
      await misc.setTopicSubscribed({ topic: topic.topic, subscribed: false });
    } catch (err) {
      setActionError(errorText(err));
      return;
    }
    await onChanged();
  };
  return (
    <>
      {readError && <InlineError>{readError}</InlineError>}
      <TopicTable label="Your Topics" topics={topics} empty="No topics subscribed" action={{ label: 'Leave', run: (t) => void leave(t) }} />
      {actionError && <InlineError>{actionError}</InlineError>}
      {importError && <div className="whitespace-pre-wrap"><InlineError>{importError}</InlineError></div>}
      <Button
        variant="secondary"
        busy={importing}
        className="w-full"
        onClick={async () => {
          setImporting(true);
          try {
            await onImport();
          } finally {
            setImporting(false);
          }
        }}
      >
        Import
      </Button>
    </>
  );
}

type TabProps = {
  listed: (id: string | undefined) => Topic | undefined;
  onChain: (id: string | undefined) => Topic | undefined;
  estimate: (line: TopicLine) => Promise<EstimateNewsFeeResponse>;
  onChanged: () => Promise<void>;
  setNotice: (notice: string | null) => void;
};

function SubscribeTab({ listed, onChain, estimate, onChanged, setNotice }: TabProps) {
  const misc = useBitwindowdClient(MiscService);
  const news = useNews();
  const phone = usePhone();
  const walletPassword = useWalletPassword('subscribe-password');
  const [url, setUrl] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const line = parseTopicLine(url);
  const listedTopic = listed(line?.topic);
  const chainTopic = listedTopic ? undefined : onChain(line?.topic);
  let urlError: string | null = null;
  if (url.trim() !== '') {
    urlError = line ? (!listedTopic && !chainTopic ? lineError(line) : null) : topicLineFormatError;
  }
  const others = news.chainTopics.filter((t) => !listed(t.topic.toLowerCase()));
  const quoteKey = line && !urlError && !listedTopic && !chainTopic ? topicLineText(line) : null;
  const quote = useFeeQuote(quoteKey, () => estimate(line as TopicLine));
  const canAdd = url.trim() !== '' && !listedTopic;

  const subscribe = async (topic: Topic) => {
    setError(null);
    try {
      await misc.setTopicSubscribed({ topic: topic.topic, subscribed: true });
    } catch (err) {
      setError(errorText(err));
      return;
    }
    await onChanged();
    if (line?.topic === topic.topic.toLowerCase()) {
      setUrl('');
    }
    setNotice(`Subscribed to "${topic.name}"`);
  };

  const add = async () => {
    if (!line || urlError || listedTopic) {
      return;
    }
    setBusy(true);
    try {
      if (chainTopic) {
        await subscribe(chainTopic);
        return;
      }
      const response = await misc.createTopic(
        { topic: line.topic, name: line.name, retentionDays: line.retentionDays },
        walletPassword.take(),
      );
      await onChanged();
      setNotice(`Subscribed to "${line.name}"! txid: ${response.txid.slice(0, 8)}...`);
      setUrl('');
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  const paste = async () => {
    try {
      setUrl(await navigator.clipboard.readText());
      setError(null);
    } catch (err) {
      setError(`Could not read the clipboard: ${(err as Error).message}`);
    }
  };

  let status: React.ReactNode = null;
  if (error ?? urlError) {
    status = <InlineError>{error ?? urlError}</InlineError>;
  } else if (listedTopic) {
    status = <div className="text-[12px] text-ink-2">{`${listedTopic.name} (${listedTopic.topic}) is already in Your Topics. It costs nothing.`}</div>;
  } else if (chainTopic) {
    status = <div className="text-[12px] text-ink-2">{`${chainTopic.name} (${chainTopic.topic}) is on the chain. Add subscribes to it at no cost.`}</div>;
  } else if (line) {
    status = <FeeQuoteText quote={quote} lead={`No topic ${line.topic} is on the chain. Add creates it.  `} />;
  }

  return (
    <>
      {news.topicReadError && <InlineError>{news.topicReadError}</InlineError>}
      <label htmlFor="topic-url" className="text-[13px] text-ink-2">
        Add news topic by URL:
      </label>
      <TextInput
        id="topic-url"
        value={url}
        onChange={(e) => {
          setUrl(e.target.value);
          setError(null);
        }}
        placeholder={phone ? 'e.g. 7{a1a1a1a1}US Weekly' : 'Enter URL e.g. 7{a1a1a1a1}US Weekly'}
        trailing={
          <button type="button" className="text-[13px] font-semibold hover:text-accent" onClick={paste}>
            Paste
          </button>
        }
      />
      {status}
      {others.length > 0 && (
        <>
          <div className="text-[13px] text-ink-2">Other topics on the chain:</div>
          <TopicTable label="Other topics on the chain" topics={others} action={{ label: 'Subscribe', run: (t) => void subscribe(t) }} />
        </>
      )}
      <div className="text-[12px] whitespace-pre-wrap text-ink-2">
        {'URL format: {days}{identifier}Name\nExample: 7{a1a1a1a1}US Weekly means a topic named "US Weekly" with identifier a1a1a1a1 and 7 day retention'}
      </div>
      {quoteKey && walletPassword.field}
      <Button busy={busy} disabled={!canAdd} className="w-full" onClick={add}>
        Add
      </Button>
    </>
  );
}

function CreateTopicTab({ listed, onChain, estimate, onChanged, setNotice }: TabProps) {
  const misc = useBitwindowdClient(MiscService);
  const news = useNews();
  const walletPassword = useWalletPassword('create-topic-password');
  const [name, setName] = useState('');
  const [identifier, setIdentifier] = useState('');
  const [days, setDays] = useState('7');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const retention = retentionDays(days);
  const id = identifier.trim().toLowerCase();
  const existing = listed(id) ?? onChain(id);
  let existingText: string | null = null;
  if (existing) {
    existingText = listed(existing.topic.toLowerCase())
      ? `${existing.name} (${existing.topic}) is already in Your Topics. It costs nothing.`
      : `${existing.name} (${existing.topic}) is on the chain. Subscribe to it on the Subscribe tab at no cost.`;
  }
  const inputError = identifier === '' && name === '' ? null : topicError(identifier, name, retention);
  const canCreate = (identifier !== '' || name !== '') && !existing;
  const quoteKey = inputError === null && !existing && identifier !== '' ? JSON.stringify([name, retention]) : null;
  const quote = useFeeQuote(quoteKey, () => estimate({ topic: '', name, retentionDays: retention ?? 7 }));
  const pending = news.topics.filter((t) => !t.confirmed);
  const edit = (set: (v: string) => void) => (e: React.ChangeEvent<HTMLInputElement>) => {
    set(e.target.value);
    setError(null);
  };

  const create = async () => {
    if (!canCreate || inputError !== null || retention === null) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const response = await misc.createTopic({ topic: identifier, name, retentionDays: retention }, walletPassword.take());
      await onChanged();
      setNotice(`Topic created! txid: ${response.txid.slice(0, 8)}...`);
      setIdentifier('');
      setName('');
      setDays('7');
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <>
      <div>
        <FieldLabel htmlFor="topic-name">Title</FieldLabel>
        <TextInput id="topic-name" value={name} onChange={edit(setName)} placeholder='Enter title (e.g. "US Weekly")' />
      </div>
      <div>
        <FieldLabel htmlFor="topic-id">Header Bytes (8 hex chars to identify this news type)</FieldLabel>
        <TextInput id="topic-id" value={identifier} onChange={edit(setIdentifier)} placeholder="Enter header bytes e.g. A1A1A1A1" />
      </div>
      <div>
        <FieldLabel htmlFor="topic-days">Retention Days (0 = infinite, max 255)</FieldLabel>
        <TextInput id="topic-days" inputMode="numeric" value={days} onChange={edit(setDays)} placeholder="7" />
      </div>
      {walletPassword.field}
      <Button busy={busy} disabled={!canCreate} className="w-full" onClick={create}>
        Create Topic
      </Button>
      {error ? (
        <InlineError>{error}</InlineError>
      ) : existingText ? (
        <div className="text-[12px] text-ink-2">{existingText}</div>
      ) : inputError ? (
        <InlineError>{inputError}</InlineError>
      ) : (
        <FeeQuoteText quote={quote} />
      )}
      {pending.length > 0 && (
        <div className="mt-2 flex flex-col gap-2">
          <div className="text-[13px] text-ink-2">Pending Topics (awaiting confirmation)</div>
          {pending.map((topic) => (
            <div key={topic.topic} className="flex items-center gap-2 rounded-control bg-sunken px-3 py-2">
              <span className="text-[13px]">{topic.name}</span>
              <span className="text-[12px] text-ink-2">{`(${topic.topic})`}</span>
            </div>
          ))}
        </div>
      )}
    </>
  );
}

/** Lists the new topics of an import with the fee of each, and asks before the app creates them. */
function ConfirmNewTopics({ confirm }: { confirm: Confirm }) {
  const { subunits } = useMoney();
  const walletPassword = useWalletPassword('import-password', true);
  const { topics, plan, done } = confirm;
  const count = topics.length === 1 ? '1 topic' : `${topics.length} topics`;
  const fees = topics.map((t) => t.estimate?.feeSats ?? null);
  const total = fees.includes(null)
    ? 'Network fee: unknown.'
    : `Network fee: ≈ ${subunits(fees.reduce<bigint>((sum, fee) => sum + (fee ?? 0n), 0n))}.`;
  const listedText = plan.listed === 1 ? '1 topic is already in Your Topics.' : plan.listed > 1 ? `${plan.listed} topics are already in Your Topics.` : null;
  return (
    <Dialog
      title={`Create ${count}?`}
      subtitle="These topics are not on the chain. Each one costs a fee."
      className="w-[520px]"
      onClose={() => done(null)}
      onSubmit={() => done(walletPassword.take())}
    >
      <div className="flex flex-col gap-3 text-[13px]">
        {topics.map(({ line, estimate, error }) =>
          estimate ? (
            <div key={line.topic}>{`${line.name} (${line.topic}), ${topicDaysText(line)}  ·  ≈ ${subunits(estimate.feeSats)}`}</div>
          ) : (
            <div key={line.topic} className="text-negative">{`${line.name} (${line.topic}): ${error}`}</div>
          ),
        )}
        {plan.free.map(({ topic }) => (
          <div key={topic.topic}>{`${topic.name} (${topic.topic}) is on the chain. It costs nothing.`}</div>
        ))}
        {refusedLineTexts(plan.refused).map((text) => (
          <div key={text} className="text-negative">
            {text}
          </div>
        ))}
        <div className="text-[12px] text-ink-2">{[total, listedText].filter(Boolean).join(' ')}</div>
      </div>
      {walletPassword.field}
      <div className="flex justify-end gap-1.5">
        <Button variant="ghost" onClick={() => done(null)}>
          Cancel
        </Button>
        <Button type="submit">{`Create ${count}`}</Button>
      </div>
    </Dialog>
  );
}
