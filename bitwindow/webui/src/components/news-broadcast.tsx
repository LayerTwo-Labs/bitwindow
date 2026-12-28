'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useEffect, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Field, Fields, Select } from '@/components/modern/field';
import { Icon } from '@/components/modern/icon';
import { Panel } from '@/components/modern/page';
import { Button, CardError, FactRow, FormError, Link, Note, Row, SwitchRow } from '@/components/modern/parts';
import { ReceiptButtons } from '@/components/modern/receipt';
import { useFeeQuote } from '@/components/news-parts';
import { NewsFeeRow } from '@/components/news-story';
import { Menu } from '@/components/ui';
import { MiscService, NewsAction } from '@/gen/misc/v1/misc_pb';
import { parseCoin } from '@/lib/format';
import { headlineEnd, headlineMaxBytes, storyBody, storyKinds, topicItemLabel, webLink } from '@/lib/news';
import { notifications } from '@/lib/notifications';
import { overviewKeys, useNews } from '@/lib/overview-queries';
import { useBitwindowdClient } from '@/lib/rpc';
import { useMoney } from '@/lib/unit';

const lastTopicKey = 'bitwindow.coinNews.lastBroadcastTopic';

const newsHelpText =
  'With this page you can pay a fee to broadcast news on any topic. Clicking "Broadcast" will create a transaction with an OP_RETURN output that encodes the text you have entered.\n\nThe highlighted green portion is your headline (up to 64 bytes). Press Enter to end the headline early - everything after becomes content.\n\nAnyone subscribed to the topic will see posts filtered by time and sorted by fee amount.';

/** Writes a story on a topic and broadcasts it. topic is the topic it selects first; null selects the topic of the last broadcast. */
export function BroadcastNewsPanel({
  topic: firstTopic,
  onClose,
  onManageTopics,
}: {
  topic: string | null;
  onClose: () => void;
  onManageTopics: () => void;
}) {
  const misc = useBitwindowdClient(MiscService);
  const queryClient = useQueryClient();
  const news = useNews();
  const { ticker, coin } = useMoney();
  const [topicId, setTopicId] = useState<string | null>(firstTopic);
  const [lastUsed] = useState(() => (firstTopic === null ? (localStorage.getItem(lastTopicKey) ?? '') : null));
  const [message, setMessage] = useState('');
  const [url, setUrl] = useState('');
  const [subtype, setSubtype] = useState(0);
  const [nsfw, setNsfw] = useState(false);
  const [fee, setFee] = useState('');
  const [broadcastError, setBroadcastError] = useState<string | null>(null);
  const [sending, setSending] = useState(false);
  const [help, setHelp] = useState(false);

  useEffect(() => {
    if (topicId !== null || lastUsed === null || news.topics.length === 0) {
      return;
    }
    setTopicId(news.topics.some((t) => t.topic === lastUsed) ? lastUsed : news.topics[0].topic);
  }, [topicId, lastUsed, news.topics]);

  const topic = news.topics.find((t) => t.topic === topicId) ?? null;
  const headline = message.slice(0, headlineEnd(message));
  const headlineBytes = new TextEncoder().encode(headline).length;
  const content = storyBody(message);
  const link = url.trim();
  const feeSats = fee.trim() === '' ? null : parseCoin(fee);
  let inputError: string | null = null;
  if (fee.trim() !== '' && (feeSats === null || feeSats <= 0n)) {
    inputError = 'Enter a fee greater than zero. Use up to 8 decimal places.';
  } else if (link !== '' && webLink(link) === null) {
    inputError = 'Enter a link that starts with http:// or https://.';
  }
  const canBroadcast = headline.trim() !== '' && topic !== null && inputError === null && !sending;
  const quoteKey =
    headline.trim() === '' || fee.trim() !== '' || inputError !== null
      ? null
      : JSON.stringify([headline, content, link, subtype, nsfw]);
  const quote = useFeeQuote(quoteKey, () =>
    misc.estimateNewsFee({ action: NewsAction.STORY, headline, body: content, url: link, subtype, nsfw }),
  );

  const edit =
    <T,>(set: (value: T) => void) =>
    (value: T) => {
      setBroadcastError(null);
      set(value);
    };

  const broadcast = async () => {
    if (!canBroadcast || !topic) {
      return;
    }
    setSending(true);
    setBroadcastError(null);
    try {
      await misc.broadcastNews({ topic: topic.topic, headline, content, url: link, subtype, nsfw, feeSats: feeSats ?? 0n });
      localStorage.setItem(lastTopicKey, topic.topic);
      notifications.add({ title: 'News broadcast', content: headline, kind: 'success' });
      void queryClient.invalidateQueries({ queryKey: overviewKeys.news });
      onClose();
    } catch (err) {
      setBroadcastError(errorText(err));
      setSending(false);
    }
  };

  if (help) {
    return (
      <Panel title="News Help" onClose={onClose} onBack={() => setHelp(false)}>
        <p className="text-[16px] leading-[1.25] whitespace-pre-wrap">{newsHelpText}</p>
      </Panel>
    );
  }

  const topicItems = [
    ...news.topics.map((t) => ({
      label: topicItemLabel(t, news.topics),
      checked: t.topic === topic?.topic,
      onSelect: () => edit(setTopicId)(t.topic),
    })),
    { label: 'Manage Topics', onSelect: onManageTopics },
  ];
  const quoteHint = quote.pending ? 'Checking the fee…' : quote.estimate ? `≈ ${coin(quote.estimate.feeSats)}` : 'Optional';
  const quoteDetail = quote.estimate
    ? `${quote.estimate.vsize} vB at ${quote.estimate.feeSatPerVbyte.toFixed(1)} ${ticker.subunitSingular}/vB`
    : undefined;
  return (
    <Panel
      title="Broadcast News"
      onClose={onClose}
      busy={sending}
      menu={[{ label: 'Help', onSelect: () => setHelp(true) }]}
      footer={
        <ReceiptButtons>
          <FormError error={broadcastError ?? inputError ?? quote.error} />
          <Button label="Broadcast" loading={sending} onClick={canBroadcast ? () => void broadcast() : null} />
        </ReceiptButtons>
      }
    >
      <CardError error={news.topicReadError} />
      {news.noTopics ? (
        <FactRow icon="layers" title="No news topics" trailing={<Link label="Manage Topics" onClick={onManageTopics} />} />
      ) : (
        <Menu
          align="left"
          items={topicItems}
          trigger={(open) => (
            <Row
              icon="layers"
              title={topic ? topicItemLabel(topic, news.topics) : 'Select a Topic'}
              subtitle="Topic"
              trailing={<Icon name="chevronDown" size={14} className="shrink-0 text-ink-2" />}
              onClick={open}
            />
          )}
        />
      )}
      <div className="h-1" />
      <Fields>
        <Field
          label="Message"
          value={message}
          onChange={edit(setMessage)}
          lines={5}
          detail={`Headline: ${headlineBytes}/${headlineMaxBytes} bytes`}
        />
        <Field label="Link" value={url} onChange={edit(setUrl)} placeholder="https://" inputMode="url" />
        <Select
          label="Kind"
          options={storyKinds.map(([value, label]) => ({ value, label }))}
          selected={subtype}
          onChange={edit(setSubtype)}
        />
      </Fields>
      <div className="h-1" />
      <SwitchRow title="NSFW" value={nsfw} onChange={edit(setNsfw)} />
      <NewsFeeRow value={fee} onChange={edit(setFee)} unit={ticker.symbol} placeholder={quoteHint} detail={quoteDetail} />
      <Note>The first 64 bytes, or the first line, are the headline.</Note>
    </Panel>
  );
}
