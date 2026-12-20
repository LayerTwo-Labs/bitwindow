'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useEffect, useRef, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { FeeQuoteText, Select, useFeeQuote, useMoney } from '@/components/news-parts';
import { Button, DotsMenu, InlineError, TextInput } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { MiscService, NewsAction } from '@/gen/misc/v1/misc_pb';
import { parseCoin } from '@/lib/format';
import { headlineEnd, storyBody, storyKinds, topicItemLabel, webLink } from '@/lib/news';
import { notifications } from '@/lib/notifications';
import { overviewKeys, useNews } from '@/lib/overview-queries';
import { useBitwindowdClient } from '@/lib/rpc';

const lastTopicKey = 'bitwindow.coinNews.lastBroadcastTopic';

/** A message field that marks the headline: the first 64 bytes, or the text before the first line break. */
function HeadlineTextArea({ value, onChange }: { value: string; onChange: (value: string) => void }) {
  const backdrop = useRef<HTMLDivElement>(null);
  const end = headlineEnd(value);
  const box = 'px-4 py-[10px] text-[16px] leading-[22px] whitespace-pre-wrap break-words sm:text-[14px] sm:leading-[20px]';
  return (
    <div>
      <label htmlFor="news-message" className="mb-2 block text-[12px] font-semibold">
        Message (highlighted = headline)
      </label>
      <div className="relative rounded-control bg-sunken focus-within:outline-2 focus-within:outline-offset-1 focus-within:outline-accent/60">
        <div ref={backdrop} aria-hidden className={`pointer-events-none absolute inset-0 overflow-hidden text-transparent ${box}`}>
          <mark className="rounded-[2px] bg-positive/30 text-transparent">{value.slice(0, end)}</mark>
          {value.slice(end)}
        </div>
        <textarea
          id="news-message"
          value={value}
          onChange={(e) => onChange(e.target.value)}
          onScroll={(e) => {
            if (backdrop.current) {
              backdrop.current.scrollTop = e.currentTarget.scrollTop;
            }
          }}
          placeholder="First 64 bytes (or until Enter) is the headline"
          rows={9}
          spellCheck={false}
          className={`relative block w-full resize-none bg-transparent text-ink outline-none placeholder:text-ink-2 ${box}`}
        />
      </div>
    </div>
  );
}

function NewsHelpDialog({ onClose }: { onClose: () => void }) {
  return (
    <Dialog title="News Help" className="w-[460px]" onClose={onClose} onSubmit={onClose}>
      <div className="text-[13px] whitespace-pre-wrap text-ink-2">
        {'With this page you can pay a fee to broadcast news on any topic. Clicking "Broadcast" will create a transaction with an OP_RETURN output that encodes the text you have entered.\n\nThe highlighted green portion is your headline (up to 64 bytes). Press Enter to end the headline early - everything after becomes content.\n\nAnyone subscribed to the topic will see posts filtered by time and sorted by fee amount.'}
      </div>
    </Dialog>
  );
}

/** Puts a story on the chain. topic is the topic it selects first; null selects the topic of the last broadcast. */
export function BroadcastNewsDialog({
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
  const { ticker } = useMoney();
  const walletPassword = useWalletPassword('broadcast-password');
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
  const content = storyBody(message);
  const link = url.trim();
  const feeSats = fee.trim() === '' ? null : parseCoin(fee);
  let inputError: string | null = null;
  if (fee.trim() !== '' && (feeSats === null || feeSats <= 0n)) {
    inputError = 'Enter a fee greater than zero. Use up to 8 decimal places.';
  } else if (link !== '' && webLink(link) === null) {
    inputError = 'Enter a link that starts with http:// or https://.';
  }
  const canBroadcast = headline.trim() !== '' && topic !== null;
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
    if (!canBroadcast || !topic || inputError !== null || sending) {
      return;
    }
    setSending(true);
    setBroadcastError(null);
    try {
      await misc.broadcastNews(
        {
          topic: topic.topic,
          headline,
          content,
          url: link,
          subtype,
          nsfw,
          feeSats: feeSats ?? 0n,
        },
        walletPassword.take(),
      );
      localStorage.setItem(lastTopicKey, topic.topic);
      notifications.add({ title: 'News broadcast', content: headline, kind: 'success' });
      void queryClient.invalidateQueries({ queryKey: overviewKeys.news });
      onClose();
    } catch (err) {
      setBroadcastError(errorText(err));
    } finally {
      setSending(false);
    }
  };

  return (
    <>
      <Dialog
        title="Broadcast News"
        subtitle="Broadcast News to the whole world"
        headerEnd={<DotsMenu label="Broadcast News menu" items={[{ label: 'Help', onSelect: () => setHelp(true) }]} />}
        onClose={onClose}
        onSubmit={broadcast}
      >
        {news.topicReadError && <InlineError>{news.topicReadError}</InlineError>}
        {news.noTopics ? (
          <div className="flex items-center gap-3">
            <span className="text-[13px] text-ink-2">No news topics</span>
            <Button variant="secondary" onClick={onManageTopics}>
              Manage Topics
            </Button>
          </div>
        ) : (
          <Select
            label="Topic"
            value={topic?.topic ?? null}
            placeholder="Select a topic"
            options={news.topics.map((t) => ({ value: t.topic, label: topicItemLabel(t, news.topics) }))}
            onChange={edit(setTopicId)}
          />
        )}
        <HeadlineTextArea value={message} onChange={edit(setMessage)} />
        <div className="flex gap-3">
          <TextInput
            aria-label="Link URL"
            placeholder="Link URL (optional)"
            value={url}
            onChange={(e) => edit(setUrl)(e.target.value)}
            className="min-w-0 flex-1"
          />
          <Select
            label="Story kind"
            value={subtype}
            options={storyKinds.map(([value, label]) => ({ value, label }))}
            onChange={edit(setSubtype)}
            className="w-[110px] shrink-0"
          />
        </div>
        <div className="flex items-center gap-3">
          <label className="flex items-center gap-2 text-[13px]">
            <input type="checkbox" checked={nsfw} onChange={(e) => edit(setNsfw)(e.target.checked)} />
            NSFW
          </label>
          <TextInput
            aria-label="Fee"
            placeholder="Fee (optional)"
            inputMode="decimal"
            value={fee}
            onChange={(e) => edit(setFee)(e.target.value)}
            className="min-w-0 flex-1"
            trailing={<span className="text-[12px] text-ink-2">{ticker.symbol}</span>}
          />
        </div>
        {walletPassword.field}
        {broadcastError || inputError ? (
          <InlineError>{broadcastError ?? inputError}</InlineError>
        ) : (
          <FeeQuoteText quote={quote} />
        )}
        <Button type="submit" busy={sending} disabled={!canBroadcast} className="w-full">
          Broadcast
        </Button>
      </Dialog>
      {help && <NewsHelpDialog onClose={() => setHelp(false)} />}
    </>
  );
}
