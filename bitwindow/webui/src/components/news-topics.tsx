'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Field, FieldButton, Fields } from '@/components/modern/field';
import { Panel } from '@/components/modern/page';
import {
  Button,
  CardError,
  Empty,
  FactRow,
  FormError,
  GroupTitle,
  Link,
  Note,
  Row,
  SumRow,
  ValueRow,
} from '@/components/modern/parts';
import { type FeeQuote, useFeeQuote } from '@/components/news-parts';
import { TransactionPanel } from '@/components/transaction-panel';
import { copyText } from '@/components/ui';
import { type EstimateNewsFeeResponse, MiscService, NewsAction, type Topic } from '@/gen/misc/v1/misc_pb';
import { shortId } from '@/lib/format';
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
  topicLabel,
  topicLineFormatError,
  topicLineText,
} from '@/lib/news';
import { notifications } from '@/lib/notifications';
import { overviewKeys, useNews } from '@/lib/overview-queries';
import { useBitwindowdClient } from '@/lib/rpc';
import { useMoney } from '@/lib/unit';

type NewTopic = { line: TopicLine; estimate: EstimateNewsFeeResponse | null; error: string | null };
type Confirm = { topics: NewTopic[]; plan: TopicImport; done: (create: boolean) => void };
type Step = { kind: 'topic'; topic: string } | { kind: 'create' } | { kind: 'add' } | { kind: 'transaction'; txid: string };
type Result = { added: number; refused: { where: string; reason: string }[] };

function toast(title: string) {
  notifications.add({ title, content: '', kind: 'success' });
}

/** "Forever", "1 day" or "7 days". */
export function retentionText(days: number): string {
  return days <= 0 ? 'Forever' : days === 1 ? '1 day' : `${days} days`;
}

/** The network fee of a quote, or null while it has none. */
function quoteText(quote: FeeQuote, coin: (sats: bigint) => string): string | null {
  if (quote.pending) {
    return 'Checking the fee…';
  }
  return quote.estimate ? `≈ ${coin(quote.estimate.feeSats)}` : null;
}

function FeeLine({ value }: { value: string | null }) {
  return value === null ? null : (
    <div className="pt-2">
      <ValueRow label="Network Fee" value={value} />
    </div>
  );
}

/** The topics that the user reads, and the other topics on the chain. Its rows open a step in the same panel. */
export function TopicsPanel({ onClose }: { onClose: () => void }) {
  const misc = useBitwindowdClient(MiscService);
  const queryClient = useQueryClient();
  const news = useNews();
  const [steps, setSteps] = useState<Step[]>([]);
  const [confirm, setConfirm] = useState<Confirm | null>(null);
  const [importError, setImportError] = useState<string | null>(null);
  const [subscribeError, setSubscribeError] = useState<string | null>(null);
  const reload = () => queryClient.invalidateQueries({ queryKey: overviewKeys.topics });
  const listed = (id: string | undefined) => news.topics.find((t) => t.topic.toLowerCase() === id);
  const onChain = (id: string | undefined) => news.chainTopics.find((t) => t.topic.toLowerCase() === id);
  const others = news.chainTopics.filter((t) => !listed(t.topic.toLowerCase()));
  const push = (step: Step) => setSteps([...steps, step]);
  const pop = () => setSteps(steps.slice(0, -1));

  const estimateTopic = (line: TopicLine) =>
    misc.estimateNewsFee({ action: NewsAction.TOPIC, topicName: line.name, retentionDays: line.retentionDays });

  const subscribe = async (topic: Topic): Promise<boolean> => {
    setSubscribeError(null);
    try {
      await misc.setTopicSubscribed({ topic: topic.topic, subscribed: true });
    } catch (err) {
      setSubscribeError(errorText(err));
      return false;
    }
    await reload();
    toast(`Subscribed to "${topic.name}"`);
    return true;
  };

  /** Subscribes to the free topics of plan, and creates its new topics after the user accepts the fees. */
  const runImport = async (plan: TopicImport): Promise<Result | null> => {
    if (plan.toCreate.length > 0) {
      const priced = await Promise.all(
        plan.toCreate.map(({ line }) =>
          estimateTopic(line).then(
            (estimate) => ({ line, estimate, error: null }),
            (err: unknown) => ({ line, estimate: null, error: errorText(err) }),
          ),
        ),
      );
      const create = await new Promise<boolean>((done) => setConfirm({ topics: priced, plan, done }));
      setConfirm(null);
      if (!create) {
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
        await misc.createTopic({ topic: line.topic, name: line.name, retentionDays: line.retentionDays });
        added++;
      } catch (err) {
        refused.push({ where, reason: errorText(err) });
      }
    }
    await reload();
    return { added, refused };
  };

  const report = (result: Result, head: string, added: string, none: string) => {
    if (result.refused.length > 0) {
      setImportError([head, ...refusedLineTexts(result.refused)].join('\n'));
    }
    if (result.added > 0) {
      toast(added);
    } else if (result.refused.length === 0) {
      toast(none);
    }
  };

  const exportTopics = async () => {
    try {
      await copyText(news.topics.map(topicLineText).join('\n'));
    } catch (err) {
      setImportError(errorText(err));
      return;
    }
    toast('Topics exported to clipboard');
  };

  const importTopics = async () => {
    setImportError(null);
    let text: string;
    try {
      text = await navigator.clipboard.readText();
    } catch (err) {
      setImportError(`Could not read the clipboard: ${errorText(err)}`);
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

  if (confirm) {
    return <ImportPanel confirm={confirm} />;
  }
  const step = steps[steps.length - 1];
  if (step?.kind === 'transaction') {
    return <TransactionPanel txid={step.txid} onClose={onClose} onBack={pop} />;
  }
  if (step?.kind === 'topic') {
    const topic = news.topics.find((t) => t.topic === step.topic);
    if (topic) {
      return (
        <TopicPanel
          topic={topic}
          onBack={pop}
          onLeft={async () => {
            await reload();
            pop();
          }}
          onTransaction={() => push({ kind: 'transaction', txid: topic.txid })}
        />
      );
    }
  }
  if (step?.kind === 'add') {
    return (
      <AddTopicPanel
        listed={listed}
        onChain={onChain}
        estimate={estimateTopic}
        subscribe={subscribe}
        subscribeError={subscribeError}
        onAdded={async (name, txid) => {
          await reload();
          toast(`Subscribed to "${name}"! txid: ${txid.slice(0, 8)}...`);
          pop();
        }}
        onBack={pop}
      />
    );
  }
  if (step?.kind === 'create') {
    return (
      <CreateTopicPanel
        listed={listed}
        onChain={onChain}
        estimate={estimateTopic}
        onCreated={async (txid) => {
          await reload();
          toast(`Topic created! txid: ${txid.slice(0, 8)}...`);
          pop();
        }}
        onBack={pop}
      />
    );
  }

  return (
    <Panel
      title="Topics"
      onClose={onClose}
      menu={[
        { label: 'Import', onSelect: () => void importTopics() },
        { label: 'Export', onSelect: () => void exportTopics() },
        { label: 'Restore Defaults', onSelect: () => void restoreDefaults() },
      ]}
      footer={
        <div className="flex flex-col gap-3">
          <Button label="Create Topic" onClick={() => push({ kind: 'create' })} />
          <Button label="Add by URL" secondary onClick={() => push({ kind: 'add' })} />
        </div>
      }
    >
      <CardError error={news.topicReadError} />
      {importError && (
        <div className="whitespace-pre-line">
          <FormError error={importError} />
        </div>
      )}
      {news.topics.length === 0 && <Empty>No topics subscribed</Empty>}
      {news.topics.map((topic) => (
        <Row
          key={topic.topic}
          icon="layers"
          accent={!topic.confirmed}
          title={topicLabel(topic, news.topics)}
          subtitle={`${topic.topic} · ${topic.confirmed ? retentionText(topic.retentionDays) : 'Pending'}`}
          onClick={() => push({ kind: 'topic', topic: topic.topic })}
        />
      ))}
      {others.length > 0 && (
        <>
          <GroupTitle>Other Topics on the Chain</GroupTitle>
          <CardError error={subscribeError} />
          {others.map((topic) => (
            <FactRow
              key={topic.topic}
              icon="layers"
              title={topicLabel(topic, others)}
              subtitle={topic.topic}
              trailing={<Link label="Subscribe" onClick={() => void subscribe(topic)} />}
            />
          ))}
        </>
      )}
    </Panel>
  );
}

/** One topic of the user. */
function TopicPanel({
  topic,
  onBack,
  onLeft,
  onTransaction,
}: {
  topic: Topic;
  onBack: () => void;
  onLeft: () => Promise<void>;
  onTransaction: () => void;
}) {
  const misc = useBitwindowdClient(MiscService);
  const [error, setError] = useState<string | null>(null);
  const leave = async () => {
    setError(null);
    try {
      await misc.setTopicSubscribed({ topic: topic.topic, subscribed: false });
    } catch (err) {
      setError(errorText(err));
      return;
    }
    await onLeft();
  };
  return (
    <Panel
      title={topic.name}
      onClose={onBack}
      onBack={onBack}
      footer={
        <>
          <FormError error={error} />
          <Button label="Leave" secondary onClick={() => void leave()} />
        </>
      }
    >
      <ValueRow label="Identifier" value={topic.topic} onClick={() => void copyText(topic.topic)} />
      <ValueRow label="Retention" value={retentionText(topic.retentionDays)} />
      <ValueRow label="Status" value={topic.confirmed ? 'Confirmed' : 'Pending'} />
      {topic.txid !== '' && (
        <>
          <ValueRow label="Transaction" value={shortId(topic.txid)} title={topic.txid} onClick={() => void copyText(topic.txid)} />
          <GroupTitle>Other Actions</GroupTitle>
          <Row icon="arrowRightLeft" title="Show Transaction" onClick={onTransaction} />
        </>
      )}
    </Panel>
  );
}

type Lookup = (id: string | undefined) => Topic | undefined;

/** Adds a topic by its URL. A topic that is not on the chain costs a fee. */
function AddTopicPanel({
  listed,
  onChain,
  estimate,
  subscribe,
  subscribeError,
  onAdded,
  onBack,
}: {
  listed: Lookup;
  onChain: Lookup;
  estimate: (line: TopicLine) => Promise<EstimateNewsFeeResponse>;
  subscribe: (topic: Topic) => Promise<boolean>;
  subscribeError: string | null;
  onAdded: (name: string, txid: string) => Promise<void>;
  onBack: () => void;
}) {
  const misc = useBitwindowdClient(MiscService);
  const { coin } = useMoney();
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
  const quote = useFeeQuote(line && !urlError && !listedTopic && !chainTopic ? topicLineText(line) : null, () =>
    estimate(line as TopicLine),
  );
  const canAdd = url.trim() !== '' && !listedTopic && urlError === null;
  let state: string | undefined;
  if (listedTopic) {
    state = `${listedTopic.name} (${listedTopic.topic}) is already in Your Topics. It costs nothing.`;
  } else if (chainTopic) {
    state = `${chainTopic.name} (${chainTopic.topic}) is on the chain. Add subscribes to it at no cost.`;
  } else if (line && urlError === null) {
    state = `No topic ${line.topic} is on the chain. Add creates it.`;
  }

  const add = async () => {
    if (!line || urlError || listedTopic) {
      return;
    }
    setBusy(true);
    setError(null);
    if (chainTopic) {
      const done = await subscribe(chainTopic);
      setBusy(false);
      if (done) {
        onBack();
      }
      return;
    }
    let txid: string;
    try {
      txid = (await misc.createTopic({ topic: line.topic, name: line.name, retentionDays: line.retentionDays })).txid;
    } catch (err) {
      setError(errorText(err));
      setBusy(false);
      return;
    }
    setBusy(false);
    await onAdded(line.name, txid);
  };

  const paste = async () => {
    try {
      setUrl(await navigator.clipboard.readText());
    } catch (err) {
      setError(`Could not read the clipboard: ${errorText(err)}`);
    }
  };

  return (
    <Panel
      title="Add by URL"
      onClose={onBack}
      onBack={onBack}
      busy={busy}
      footer={
        <>
          <FormError error={error ?? subscribeError ?? urlError ?? quote.error} />
          <Button label="Add" loading={busy} onClick={canAdd ? () => void add() : null} />
        </>
      }
    >
      <Field
        label="Topic URL"
        value={url}
        onChange={(v) => {
          setUrl(v);
          setError(null);
        }}
        placeholder="7{a1a1a1a1}US Weekly"
        detail={state}
        trailing={<FieldButton icon="clipboardPaste" label="Paste" onClick={() => void paste()} />}
      />
      <FeeLine value={quoteText(quote, coin)} />
      <Note>
        <span className="whitespace-pre-line">
          {
            'URL format: {days}{identifier}Name\nExample: 7{a1a1a1a1}US Weekly means a topic named "US Weekly" with identifier a1a1a1a1 and 7 day retention'
          }
        </span>
      </Note>
    </Panel>
  );
}

/** Creates a topic on the chain. */
function CreateTopicPanel({
  listed,
  onChain,
  estimate,
  onCreated,
  onBack,
}: {
  listed: Lookup;
  onChain: Lookup;
  estimate: (line: TopicLine) => Promise<EstimateNewsFeeResponse>;
  onCreated: (txid: string) => Promise<void>;
  onBack: () => void;
}) {
  const misc = useBitwindowdClient(MiscService);
  const { coin } = useMoney();
  const [name, setName] = useState('');
  const [identifier, setIdentifier] = useState('');
  const [days, setDays] = useState('7');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const retention = retentionDays(days);
  const id = identifier.trim().toLowerCase();
  const existing = listed(id) ?? onChain(id);
  let note: string | undefined;
  if (existing) {
    note = listed(existing.topic.toLowerCase())
      ? `${existing.name} (${existing.topic}) is already in Your Topics. It costs nothing.`
      : `${existing.name} (${existing.topic}) is on the chain. Subscribe to it at no cost.`;
  }
  const inputError = identifier === '' && name === '' ? null : topicError(identifier, name, retention);
  const canCreate = (identifier !== '' || name !== '') && !existing && inputError === null;
  const quote = useFeeQuote(
    inputError === null && !existing && identifier !== '' ? JSON.stringify([name, retention]) : null,
    () => estimate({ topic: '', name, retentionDays: retention ?? 7 }),
  );
  const edit = (set: (v: string) => void) => (v: string) => {
    set(v);
    setError(null);
  };

  const create = async () => {
    if (!canCreate || retention === null) {
      return;
    }
    setBusy(true);
    setError(null);
    let txid: string;
    try {
      txid = (await misc.createTopic({ topic: identifier, name, retentionDays: retention })).txid;
    } catch (err) {
      setError(errorText(err));
      setBusy(false);
      return;
    }
    setBusy(false);
    await onCreated(txid);
  };

  return (
    <Panel
      title="Create Topic"
      onClose={onBack}
      onBack={onBack}
      busy={busy}
      footer={
        <>
          <FormError error={error ?? (note === undefined ? (inputError ?? quote.error) : null)} />
          <Button label="Create Topic" loading={busy} onClick={canCreate ? () => void create() : null} />
        </>
      }
    >
      <Fields>
        <Field label="Title" value={name} onChange={edit(setName)} placeholder="US Weekly" />
        <Field
          label="Header Bytes (8 Hex Characters)"
          value={identifier}
          onChange={edit(setIdentifier)}
          placeholder="A1A1A1A1"
          detail={note}
        />
        <Field
          label="Retention Days (0 = Infinite, Max 255)"
          value={days}
          onChange={edit(setDays)}
          placeholder="7"
          inputMode="numeric"
        />
      </Fields>
      <FeeLine value={quoteText(quote, coin)} />
    </Panel>
  );
}

/** Lists the topics of an import with the fee of each, and asks before the app creates them. */
function ImportPanel({ confirm }: { confirm: Confirm }) {
  const { coin } = useMoney();
  const { topics, plan, done } = confirm;
  const count = topics.length === 1 ? '1 Topic' : `${topics.length} Topics`;
  const fees = topics.map((t) => t.estimate?.feeSats ?? null);
  const total = fees.includes(null) ? 'Unknown' : `≈ ${coin(fees.reduce<bigint>((sum, fee) => sum + (fee ?? 0n), 0n))}`;
  const listedText =
    plan.listed === 1 ? '1 topic is already in Your Topics.' : plan.listed > 1 ? `${plan.listed} topics are already in Your Topics.` : null;
  return (
    <Panel
      title={`Create ${count}?`}
      onClose={() => done(false)}
      onBack={() => done(false)}
      footer={<Button label={`Create ${count}`} onClick={() => done(true)} />}
    >
      <p className="pb-2 text-[16px] leading-[1.25]">These topics are not on the chain. Each one costs a fee.</p>
      {topics.map(({ line, estimate, error }) => (
        <FactRow
          key={line.topic}
          icon="layers"
          title={line.name}
          subtitle={`${line.topic} · ${topicDaysText(line)}`}
          detail={error && <div className="line-clamp-4 text-[14px] leading-[1.25] text-negative">{error}</div>}
          trailing={estimate && <span className="shrink-0 text-[16px]">{`≈ ${coin(estimate.feeSats)}`}</span>}
        />
      ))}
      {plan.free.map(({ topic }) => (
        <FactRow key={topic.topic} icon="layers" title={topic.name} subtitle={`${topic.topic} · On the chain, no fee`} />
      ))}
      {plan.refused.length > 0 && (
        <div className="whitespace-pre-line">
          <FormError error={refusedLineTexts(plan.refused).join('\n')} />
        </div>
      )}
      {listedText && <Note>{listedText}</Note>}
      <SumRow label="Network Fee" value={total} />
    </Panel>
  );
}
