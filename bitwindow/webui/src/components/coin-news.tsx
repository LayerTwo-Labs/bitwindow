'use client';

import { type ReactNode, useEffect, useState } from 'react';
import { HomePanelsProvider, useHomePanelState, useHomePanels } from '@/components/home-panels';
import { ListCard, type MenuItem, ToolPage } from '@/components/modern/page';
import { CardError, Empty, Link, PillTabs, RoundButton, Row, SectionHead, SkeletonRows } from '@/components/modern/parts';
import { CoinAmount } from '@/components/modern/unit';
import { BroadcastNewsPanel } from '@/components/news-broadcast';
import { StoryPanel } from '@/components/news-story';
import { cx } from '@/components/ui';
import type { CoinNews, Topic } from '@/gen/misc/v1/misc_pb';
import { eventTime } from '@/lib/activity';
import { paymentInMode } from '@/lib/mode';
import {
  decodeHiddenTopics,
  noStoriesText,
  shownTopics,
  storyKey,
  storyMeta,
  storyTime,
  toggleHidden,
  topicLabel,
  webLink,
} from '@/lib/news';
import { useNews, usePrefetchComments } from '@/lib/overview-queries';
import { usePhone } from '@/lib/phone';

const hiddenTopicsKey = 'bitwindow.coinNews.hiddenTopics';
const readStoriesKey = 'bitwindow.coinNews.readStories';
const tabKey = 'bitwindow.coinNews.tab';
const readLimit = 1000;
const loadingText = 'Waiting for backend to boot and for it to load coin news..';

/** The topics that Coin News hides. A new topic shows. */
function useHiddenTopics() {
  const [hidden, setHidden] = useState<string[]>([]);
  useEffect(() => setHidden(decodeHiddenTopics(localStorage.getItem(hiddenTopicsKey))), []);
  const toggle = (topic: string) => {
    const next = toggleHidden(hidden, topic);
    setHidden(next);
    localStorage.setItem(hiddenTopicsKey, JSON.stringify(next));
  };
  return { hidden, toggle };
}

/** The keys of the stories that the user opened. */
function useReadStories() {
  const [read, setRead] = useState<string[]>([]);
  useEffect(() => setRead(decodeHiddenTopics(localStorage.getItem(readStoriesKey))), []);
  const add = (key: string) => {
    const next = [...read.filter((k) => k !== key), key].slice(-readLimit);
    setRead(next);
    localStorage.setItem(readStoriesKey, JSON.stringify(next));
  };
  return { read, add };
}

/** "12 min ago", "6 h ago", then the day. */
export function storyAge(story: CoinNews, now: Date): string {
  return storyTime(story, (time) => {
    const minutes = Math.floor((now.getTime() - time.getTime()) / 60_000);
    if (minutes < 1) {
      return 'Now';
    }
    if (minutes < 60) {
      return `${minutes} min ago`;
    }
    if (minutes < 24 * 60) {
      return `${Math.floor(minutes / 60)} h ago`;
    }
    return eventTime(time, now);
  });
}

/** The current stories of the topics that the user shows. */
function useShownNews() {
  const news = useNews();
  const { hidden, toggle } = useHiddenTopics();
  const selected = shownTopics(news.topics, hidden);
  const label = (id: string) => {
    const topic = news.topics.find((t) => t.topic === id);
    return topic ? topicLabel(topic, news.topics) : id;
  };
  return {
    news,
    selected,
    toggle,
    label,
    entries: news.news.filter((n) => !n.outdated && selected.includes(n.topic)),
    broadcastTopic: selected.length === 1 ? selected[0] : null,
  };
}

function TopicLetter({ topic }: { topic: string }) {
  return (
    <span className="flex size-9 shrink-0 items-center justify-center rounded-full bg-canvas text-[14px] font-medium">
      {topic.slice(0, 1).toUpperCase()}
    </span>
  );
}

/** One story: its topic, its age and its headline. */
function StoryCard({ story, topic, onOpen }: { story: CoinNews; topic: string; onOpen: () => void }) {
  return (
    <button
      type="button"
      onClick={onOpen}
      className="flex h-full w-full flex-col rounded-[20px] bg-surface p-4 text-left hover:brightness-[0.98]"
    >
      <span className="flex items-center gap-2.5">
        <TopicLetter topic={topic} />
        <span className="flex min-w-0 flex-1 flex-col">
          <span className="truncate text-[15px] font-medium">{topic}</span>
          <span className="text-[13px] text-ink-2">{storyAge(story, new Date())}</span>
        </span>
      </span>
      <span className="mt-3 text-[16px] leading-[1.25] font-medium break-words">{story.headline}</span>
    </button>
  );
}

function NoNewsTopics({ onManage }: { onManage: () => void }) {
  return (
    <div className="flex flex-col items-center">
      <Empty>No news topics</Empty>
      <Link label="Manage Topics" onClick={onManage} />
    </div>
  );
}

/** Opens the story of key in the right column. */
function useOpenStory(onRead: (key: string) => void) {
  const panels = useHomePanels();
  return (key: string) => {
    onRead(key);
    panels.show((close) => <StoryPanel key={key} storyKey={key} onClose={close} />, true);
  };
}

/** Opens Broadcast News on topic in the right column. */
function useOpenBroadcast() {
  const panels = useHomePanels();
  return (topic: string | null) =>
    panels.show((close) => (
      <BroadcastNewsPanel key={`broadcast:${topic}`} topic={topic} onClose={close} onManageTopics={panels.manageTopics} />
    ), true);
}

/** The heading and the newest stories of the topics of the user, for Home. */
export function CoinNewsSection({ onSeeAll }: { onSeeAll: () => void }) {
  const { news, entries, label, broadcastTopic, selected } = useShownNews();
  const panels = useHomePanels();
  const { add } = useReadStories();
  const open = useOpenStory(add);
  const broadcast = useOpenBroadcast();
  const phone = usePhone();
  usePrefetchComments(entries.slice(0, 3).map((s) => s.itemId));
  return (
    <section aria-label="Coin News" className="flex flex-col @container">
      <SectionHead
        title="Coin News"
        actions={
          <>
            {paymentInMode('news') && (
              <Link label="Broadcast News" onClick={news.topics.length === 0 ? null : () => broadcast(broadcastTopic)} />
            )}
            <Link label="See All ›" onClick={onSeeAll} />
          </>
        }
      />
      <div className="mt-3 flex flex-col gap-3">
        <CardError error={news.readError} />
        {news.noTopics ? (
          <div className="rounded-[20px] bg-surface p-5">
            <NoNewsTopics onManage={panels.manageTopics} />
          </div>
        ) : news.loading ? (
          <div className="rounded-[20px] bg-surface p-5">
            <SkeletonRows label={loadingText} count={1} />
          </div>
        ) : entries.length === 0 ? (
          <div className="rounded-[20px] bg-surface p-5">
            <Empty>{noStoriesText(news.news, news.topics, selected, news.read)}</Empty>
          </div>
        ) : (
          <div
            className={
              phone
                ? 'flex snap-x snap-mandatory gap-3 overflow-x-auto [scrollbar-width:none]'
                : 'grid grid-cols-2 gap-4 @min-[700px]:grid-cols-3'
            }
          >
            {entries.slice(0, 3).map((story, i) => (
              <div
                key={storyKey(story)}
                className={phone ? 'flex w-[280px] shrink-0 snap-start' : cx('flex', i === 2 && 'hidden @min-[700px]:flex')}
              >
                <StoryCard story={story} topic={label(story.topic)} onOpen={() => open(storyKey(story))} />
              </div>
            ))}
          </div>
        )}
      </div>
    </section>
  );
}

function StoryRow({
  story,
  topic,
  read,
  onOpen,
}: {
  story: CoinNews;
  topic: string | null;
  read: boolean;
  onOpen: () => void;
}) {
  const host = webLink(story.url)?.host;
  return (
    <Row
      icon="bookOpen"
      accent={story.pending}
      title={story.headline}
      titleLines="all"
      titleClassName={read ? 'text-ink-2' : undefined}
      subtitle={[storyMeta(story, topic, storyAge(story, new Date())), host].filter(Boolean).join(' · ')}
      trailing={<CoinAmount sats={story.feeSats} />}
      chevron
      onClick={onOpen}
    />
  );
}

/** "Last 7 Days", when each of topics keeps its stories for the same time. */
function periodText(topics: Topic[]): string | null {
  const days = new Set(topics.map((t) => t.retentionDays));
  if (days.size !== 1) {
    return null;
  }
  const [only] = days;
  return only <= 0 ? null : only === 1 ? 'Last Day' : `Last ${only} Days`;
}

/** Every current story of the topics that the user shows, with a search and a tab for each topic. */
export function CoinNewsPage() {
  const state = useHomePanelState();
  return (
    <HomePanelsProvider value={state.panels}>
      <CoinNewsList panel={state.panel} phonePage={state.phonePage} />
    </HomePanelsProvider>
  );
}

function CoinNewsList({ panel, phonePage }: { panel: ReactNode; phonePage: boolean }) {
  const { news, selected, toggle, label } = useShownNews();
  const panels = useHomePanels();
  const { read, add } = useReadStories();
  const open = useOpenStory(add);
  const broadcast = useOpenBroadcast();
  const [query, setQuery] = useState('');
  const [tab, setTab] = useState('');
  useEffect(() => setTab(localStorage.getItem(tabKey) ?? ''), []);
  const pick = (topic: string) => {
    setTab(topic);
    localStorage.setItem(tabKey, topic);
  };
  const shown = news.topics.filter((t) => selected.includes(t.topic));
  const topic = shown.find((t) => t.topic === tab) ?? null;
  const needle = query.trim().toLowerCase();
  const stories = news.news.filter(
    (s) =>
      !s.outdated &&
      selected.includes(s.topic) &&
      (topic === null || s.topic === topic.topic) &&
      `${s.headline}\n${s.content}\n${s.url}`.toLowerCase().includes(needle),
  );
  const ids = topic ? [topic.topic] : shown.map((t) => t.topic);
  const empty =
    needle !== '' && news.read && ids.length > 0
      ? `No stories match "${query.trim()}".`
      : noStoriesText(news.news, news.topics, ids, news.read);
  const period = periodText(topic ? [topic] : shown);
  const filter: MenuItem[] = [
    ...news.topics.map((t) => ({
      label: `${selected.includes(t.topic) ? 'Hide' : 'Show'} ${topicLabel(t, news.topics)}`,
      onSelect: () => toggle(t.topic),
    })),
    { label: 'Manage Topics', onSelect: panels.manageTopics },
  ];
  return (
    <ToolPage
      title="Coin News"
      search={{ query, onQuery: setQuery, placeholder: 'Search coin news...' }}
      filter={filter}
      actions={
        paymentInMode('news') && (
          <RoundButton
            icon="plus"
            label="Broadcast News"
            onClick={news.topics.length === 0 ? null : () => broadcast(topic?.topic ?? (selected.length === 1 ? selected[0] : null))}
          />
        )
      }
      tabs={
        shown.length > 0 ? (
          <PillTabs
            onCard={false}
            tabs={[{ id: '', label: 'All' }, ...shown.map((t) => ({ id: t.topic, label: topicLabel(t, news.topics) }))]}
            selected={topic?.topic ?? ''}
            onChange={pick}
          />
        ) : undefined
      }
      panel={panel}
      phonePage={phonePage}
    >
      {news.noTopics ? (
        <>
          <CardError error={news.readError} />
          <div className="rounded-[20px] bg-surface p-5">
            <NoNewsTopics onManage={panels.manageTopics} />
          </div>
        </>
      ) : (
        <ListCard
          title={topic ? topicLabel(topic, news.topics) : 'All Stories'}
          trailing={period && <span className="text-[14px]">{period}</span>}
          error={news.readError}
          loading={news.loading ? loadingText : null}
          empty={empty}
        >
          {stories.map((s) => (
            <StoryRow
              key={storyKey(s)}
              story={s}
              topic={topic ? null : label(s.topic)}
              read={read.includes(storyKey(s))}
              onOpen={() => open(storyKey(s))}
            />
          ))}
        </ListCard>
      )}
    </ToolPage>
  );
}
