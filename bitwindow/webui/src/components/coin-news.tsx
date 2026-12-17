'use client';

import { useEffect, useRef, useState } from 'react';
import { CaretDownIcon } from '@/components/icons';
import { BroadcastNewsDialog } from '@/components/news-broadcast';
import { useMoney } from '@/components/news-parts';
import { StoryDialog } from '@/components/news-story';
import { ManageTopicsDialog } from '@/components/news-topics';
import { Button, Card, cx, DotsMenu, InlineError, RowMenu } from '@/components/ui';
import type { CoinNews, Topic } from '@/gen/misc/v1/misc_pb';
import { formatTime } from '@/lib/format';
import {
  decodeHiddenTopics,
  noStoriesText,
  shownTopics,
  storyKey,
  storyTime,
  toggleHidden,
  topicItemLabel,
  topicLabel,
  truncateHeadline,
} from '@/lib/news';
import { useNews } from '@/lib/overview-queries';
import { usePhone } from '@/lib/phone';

const hiddenTopicsKey = 'bitwindow.coinNews.hiddenTopics';

/** The topics that the Coin News card hides. A new topic shows. */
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

type Dialogs = { kind: 'story'; key: string } | { kind: 'broadcast'; topic: string | null } | { kind: 'topics' } | null;

/** On-chain news ranked by fee, within the retention of each topic. */
export function CoinNewsCard({ className }: { className?: string }) {
  const news = useNews();
  const phone = usePhone();
  const { hidden, toggle } = useHiddenTopics();
  const [dialog, setDialog] = useState<Dialogs>(null);
  const selected = shownTopics(news.topics, hidden);
  const entries = news.news.filter((n) => !n.outdated && selected.includes(n.topic));
  const label = (id: string) => {
    const topic = news.topics.find((t) => t.topic === id);
    return topic ? topicLabel(topic, news.topics) : id;
  };
  const emptyText = noStoriesText(news.news, news.topics, selected, news.read);
  const open = (story: CoinNews) => setDialog({ kind: 'story', key: storyKey(story) });
  const manageTopics = () => setDialog({ kind: 'topics' });

  let body: React.ReactNode;
  if (news.loading) {
    body = <div className="py-4 text-[13px] text-ink-2">Waiting for backend to boot and for it to load coin news..</div>;
  } else if (news.noTopics) {
    body = (
      <div className="flex flex-col items-center gap-2.5 py-4">
        <div className="text-[13px] text-ink-2">No news topics</div>
        <Button variant="secondary" onClick={manageTopics}>
          Manage Topics
        </Button>
      </div>
    );
  } else if (entries.length === 0) {
    body = <div className="py-4 text-center text-[13px] text-ink-2">{emptyText}</div>;
  } else if (phone) {
    body = entries.map((entry) => (
      <button
        key={storyKey(entry)}
        type="button"
        onClick={() => open(entry)}
        className="flex w-full items-center gap-3 border-b border-sunken px-2 py-2.5 text-left"
      >
        <div className="flex min-w-0 flex-1 flex-col gap-1">
          <span className="text-[13px] font-semibold break-words">{truncateHeadline(entry.headline)}</span>
          <span className="text-[12px] text-ink-2">{`${storyTime(entry, formatTime)} · ${label(entry.topic)}`}</span>
        </div>
        <StoryFee entry={entry} />
      </button>
    ));
  } else {
    body = <StoryTable entries={entries} label={label} onOpen={open} />;
  }

  return (
    <Card className={cx('flex min-h-0 min-w-0 flex-col', className)}>
      <div className="flex flex-wrap items-center gap-2 px-4 pt-[14px] pb-[10px]">
        <h2
          className="order-1 flex-1 text-[16px] font-semibold whitespace-nowrap"
          title="On-chain news ranked by fee, within each topic's retention window"
        >
          Coin News
        </h2>
        <div className="order-3 flex basis-full items-center gap-2 sm:order-2 sm:basis-auto">
          {news.topics.length > 0 && (
            <TopicsMenu topics={news.topics} selected={selected} onToggle={toggle} onManage={manageTopics} />
          )}
          <Button
            variant="secondary"
            className="h-8 px-3"
            disabled={news.topics.length === 0}
            onClick={() => setDialog({ kind: 'broadcast', topic: selected.length === 1 ? selected[0] : null })}
          >
            Broadcast News
          </Button>
        </div>
        <div className="order-2 sm:order-3">
          <DotsMenu label="Coin News menu" items={[{ label: 'Manage Topics', onSelect: manageTopics }]} />
        </div>
      </div>
      {news.readError && (
        <div className="px-4 pb-2">
          <InlineError>{news.readError}</InlineError>
        </div>
      )}
      <div className="flex min-h-0 flex-1 flex-col overflow-auto px-2 pb-2">{body}</div>
      {dialog?.kind === 'story' && <StoryDialog storyKey={dialog.key} onClose={() => setDialog(null)} />}
      {dialog?.kind === 'broadcast' && (
        <BroadcastNewsDialog topic={dialog.topic} onClose={() => setDialog(null)} onManageTopics={manageTopics} />
      )}
      {dialog?.kind === 'topics' && <ManageTopicsDialog onClose={() => setDialog(null)} />}
    </Card>
  );
}

function StoryFee({ entry }: { entry: CoinNews }) {
  const { coin } = useMoney();
  return <span className="shrink-0 text-[13px] font-semibold">{coin(entry.feeSats)}</span>;
}

const storyColumns = 'grid grid-cols-[130px_110px_120px_minmax(0,1fr)_30px] items-center gap-x-3';

function StoryTable({ entries, label, onOpen }: { entries: CoinNews[]; label: (topic: string) => string; onOpen: (story: CoinNews) => void }) {
  const { coin } = useMoney();
  return (
    <div role="table" aria-label="Coin News" className="flex flex-col">
      <div role="row" className={cx(storyColumns, 'sticky top-0 z-10 h-[30px] border-b border-sunken bg-surface px-[10px] text-[12px] text-ink-2')}>
        <span>Fees</span>
        <span>Time</span>
        <span>Topic</span>
        <span>Headline</span>
        <span />
      </div>
      {entries.map((entry) => {
        const headline = truncateHeadline(entry.headline);
        return (
          <div
            key={storyKey(entry)}
            role="row"
            tabIndex={0}
            onClick={() => onOpen(entry)}
            onKeyDown={(e) => {
              if (e.key === 'Enter' || e.key === ' ') {
                e.preventDefault();
                onOpen(entry);
              }
            }}
            className={cx(storyColumns, 'h-[40px] shrink-0 cursor-pointer border-b border-sunken px-[10px] outline-none hover:bg-canvas focus-visible:bg-canvas')}
          >
            <span className="text-[13px] whitespace-nowrap">{coin(entry.feeSats)}</span>
            <span className="text-[13px] whitespace-nowrap">{storyTime(entry, formatTime)}</span>
            <span className="justify-self-start truncate rounded-small bg-chip px-[10px] py-0.5 text-[12px] font-semibold">
              {label(entry.topic)}
            </span>
            <span className="truncate text-[13px]" title={entry.headline}>
              {headline}
            </span>
            <RowMenu label="Story menu" items={[{ label: 'Show Details', onSelect: () => onOpen(entry) }]} />
          </div>
        );
      })}
    </div>
  );
}

/** Selects the topics that the card shows. */
function TopicsMenu({
  topics,
  selected,
  onToggle,
  onManage,
}: {
  topics: Topic[];
  selected: string[];
  onToggle: (topic: string) => void;
  onManage: () => void;
}) {
  const [open, setOpen] = useState(false);
  const [search, setSearch] = useState('');
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!open) {
      return;
    }
    const onDown = (e: MouseEvent) => {
      if (!ref.current?.contains(e.target as Node)) {
        setOpen(false);
      }
    };
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false);
    document.addEventListener('mousedown', onDown);
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('mousedown', onDown);
      document.removeEventListener('keydown', onKey);
    };
  }, [open]);
  const needle = search.trim().toLowerCase();
  const shown = topics.filter((t) => !needle || topicItemLabel(t, topics).toLowerCase().includes(needle));
  return (
    <div ref={ref} className="relative">
      <button
        type="button"
        aria-label="Your Topics"
        aria-expanded={open}
        onClick={() => setOpen(!open)}
        className="flex h-8 items-center gap-1.5 rounded-control bg-sunken px-[10px] text-[13px] font-semibold"
      >
        {selected.length === 1 ? '1 topic' : `${selected.length} topics`}
        <CaretDownIcon size={12} className="text-ink-2" />
      </button>
      {open && (
        <div
          role="menu"
          className="absolute top-full right-0 z-30 mt-1 flex max-h-[calc(100dvh-8rem)] w-[260px] max-w-[calc(100vw-32px)] flex-col rounded-card border border-line bg-surface py-1 shadow-[0_4px_16px_rgba(0,0,0,0.08)]"
        >
          <input
            aria-label="Search topics"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="Your Topics"
            spellCheck={false}
            className="mx-2 mb-1 h-8 rounded-control bg-sunken px-[10px] text-[16px] outline-none sm:text-[13px]"
          />
          <div className="min-h-0 flex-1 overflow-y-auto">
            {shown.map((topic) => (
              <button
                key={topic.topic}
                type="button"
                role="menuitemcheckbox"
                aria-checked={selected.includes(topic.topic)}
                onClick={() => onToggle(topic.topic)}
                className="flex w-full items-center gap-2 px-3 py-[7px] text-left text-[13px] hover:bg-canvas"
              >
                <input type="checkbox" readOnly tabIndex={-1} checked={selected.includes(topic.topic)} className="pointer-events-none" />
                <span className="truncate">{topicItemLabel(topic, topics)}</span>
              </button>
            ))}
          </div>
          <div className="mt-1 border-t border-line pt-1">
            <button
              type="button"
              role="menuitem"
              onClick={() => {
                setOpen(false);
                onManage();
              }}
              className="flex w-full px-3 py-[7px] text-left text-[13px] hover:bg-canvas"
            >
              Manage Topics
            </button>
          </div>
        </div>
      )}
    </div>
  );
}
