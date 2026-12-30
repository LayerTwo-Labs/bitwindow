'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useEffect, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Field } from '@/components/modern/field';
import { Panel, PanelAside } from '@/components/modern/page';
import { Icon } from '@/components/modern/icon';
import { Button, CardError, Empty, FormError, Link, PillTabs, Spinner, SumRow } from '@/components/modern/parts';
import { ReceiptButtons } from '@/components/modern/receipt';
import { openStoryLink, SeedAvatar, StoryLinkWarning } from '@/components/news-parts';
import { WalletAvatar } from '@/components/settings-wallet';
import { type CoinNews, type Comment, MiscService, NewsAction, type Reaction } from '@/gen/misc/v1/misc_pb';
import { useExplorer } from '@/lib/core-network';
import { formatTime, groupThousands, shortId } from '@/lib/format';
import { paymentInMode } from '@/lib/mode';
import {
  commentThread,
  parseSats,
  reactionEmoji,
  splitHeadline,
  storyKey,
  storyMeta,
  storyText,
  storyTime,
  topicLabel,
  webLink,
} from '@/lib/news';
import { commentsQuery, overviewKeys, useNews } from '@/lib/overview-queries';
import { usePhone } from '@/lib/phone';
import { useWallets } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';
import { useMoney } from '@/lib/unit';

const maxReplyIndent = 4;

function replyIndent(depth: number): number {
  return 24 * Math.min(depth, maxReplyIndent);
}

function satsField(text: string): string {
  const sats = parseSats(text);
  return sats === null ? text : groupThousands(sats);
}

/** The Fee line of a news form. The user types the fee at the right. */
export function NewsFeeRow({
  value,
  onChange,
  unit,
  placeholder = '0',
  detail,
}: {
  value: string;
  onChange: (value: string) => void;
  unit: string;
  placeholder?: string;
  detail?: ReactNode;
}) {
  return (
    <div className="flex flex-col py-2">
      <label className="flex items-center gap-2 text-[16px] leading-[1.25]">
        <span className="text-ink-2">Fee</span>
        <span className="flex min-w-0 flex-1 items-center">
          <input
            inputMode="decimal"
            value={value}
            placeholder={placeholder}
            spellCheck={false}
            onChange={(e) => onChange(e.target.value)}
            className="min-w-0 flex-1 bg-transparent text-right text-ink outline-none placeholder:text-ink-2"
          />
          {value !== '' && <span className="whitespace-pre">{` ${unit}`}</span>}
        </span>
      </label>
      {detail && <span className="pt-1 text-[14px] leading-[1.25] text-ink-2">{detail}</span>}
    </div>
  );
}

/** The close of the story under the React sheet: Escape closes only the sheet. */
function keepStory() {}

type Reacting = { itemId: string; reactions: Reaction[]; emoji: string; onSent: () => Promise<void> };

/** One story from the news list, by its storyKey, with its comments. */
export function StoryPanel({ storyKey: key, onClose }: { storyKey: string; onClose: () => void }) {
  const news = useNews();
  const [reacting, setReacting] = useState<Reacting | null>(null);
  const phone = usePhone();
  const story = news.news.find((n) => n.itemId === key || storyKey(n) === key);
  if (!story) {
    return (
      <Panel title="Story" onClose={onClose}>
        <Empty>{news.loading ? 'Loading…' : 'This story is not in the news list.'}</Empty>
      </Panel>
    );
  }
  const back = () => setReacting(null);
  const reactPanel = reacting && (
    <ReactPanel
      key={`${reacting.itemId}:${reacting.emoji}`}
      reacting={reacting}
      onBack={back}
      onClose={phone ? back : onClose}
    />
  );
  if (reactPanel && !phone) {
    return reactPanel;
  }
  const topic = news.topics.find((t) => t.topic === story.topic);
  return (
    <>
      <Story
        story={story}
        topicName={topic ? topicLabel(topic, news.topics) : null}
        onReact={setReacting}
        onClose={reactPanel ? keepStory : onClose}
      />
      {reactPanel && (
        <PanelAside className="fixed inset-x-0 bottom-0 z-50 flex max-h-[calc(100dvh-32px)] flex-col">{reactPanel}</PanelAside>
      )}
    </>
  );
}

function Story({
  story,
  topicName,
  onReact,
  onClose,
}: {
  story: CoinNews;
  topicName: string | null;
  onReact: (reacting: Reacting) => void;
  onClose: () => void;
}) {
  const misc = useBitwindowdClient(MiscService);
  const queryClient = useQueryClient();
  const { subunits } = useMoney();
  const explorer = useExplorer();
  const canComment = story.itemId !== '';
  const canPay = canComment && paymentInMode('news');
  const read = commentsQuery(misc, story.itemId);
  const commentsKey = read.queryKey;
  const comments = useQuery({ ...read, enabled: canComment });
  const thread = commentThread(story.itemId, comments.data?.comments ?? []);
  const loadError = comments.error ? errorText(comments.error) : comments.data?.indexerError || null;
  const reload = () => queryClient.invalidateQueries({ queryKey: commentsKey });
  const [replyTo, setReplyTo] = useState<Comment | null>(null);
  const [body, setBody] = useState('');
  const [posting, setPosting] = useState(false);
  const [postError, setPostError] = useState<string | null>(null);
  const [warn, setWarn] = useState<URL | null>(null);
  const link = webLink(story.url);
  const length = [...body.trim()].length;
  const refusal = length > story.maxCommentChars ? 'The comment is longer than the story.' : null;
  const canPost = body.trim() !== '' && refusal === null && !posting;
  const takes = (c: Comment) => !c.pending && c.itemId !== '';
  const react = (itemId: string, reactions: Reaction[], onSent: () => Promise<void>) => (emoji?: string) =>
    onReact({ itemId, reactions, emoji: emoji ?? reactionEmoji[0], onSent });
  const reactStory = canPay
    ? react(story.itemId, story.reactions, () => queryClient.invalidateQueries({ queryKey: overviewKeys.news }))
    : null;
  const open = (url: URL) => openStoryLink(url, () => setWarn(url));
  const { headline, body: text } = splitHeadline(storyText(story));
  const date = storyTime(story, formatTime);
  const meta = storyMeta(story, null, date);

  const post = async () => {
    if (!canPost) {
      return;
    }
    setPosting(true);
    setPostError(null);
    try {
      await misc.commentNews({
        parentId: replyTo?.itemId ?? story.itemId,
        body: body.trim(),
        feeSats: story.feeSats,
        rootId: replyTo ? story.itemId : '',
      });
      setBody('');
      setReplyTo(null);
      await reload();
    } catch (err) {
      setPostError(errorText(err));
    } finally {
      setPosting(false);
    }
  };

  if (warn) {
    return <StoryLinkWarning link={warn} onClose={() => setWarn(null)} />;
  }
  return (
    <Panel
      title="Story"
      onClose={onClose}
      busy={posting}
      footer={
        <div className="relative">
          <ActionPill
            reactions={story.reactions}
            comments={thread.length}
            onReact={reactStory ? () => reactStory() : null}
            onOpen={link ? () => open(link) : null}
          />
          {canPay && (
            <div className="-mx-5 flex flex-col gap-1.5 border-t border-line px-5 pt-3">
              {replyTo && (
                <div className="flex items-center gap-2">
                  <span className="min-w-0 flex-1 text-[14px]">{`Reply to the comment of ${subunits(replyTo.feeSats)}`}</span>
                  <Link label="Cancel" onClick={() => setReplyTo(null)} />
                </div>
              )}
              <div className="flex items-center gap-2">
                <OwnAvatar />
                <div className="min-w-0 flex-1">
                  <Field
                    value={body}
                    onChange={setBody}
                    placeholder="Comment"
                    round
                    autoFocus={replyTo !== null}
                    onSubmit={canPost ? () => void post() : undefined}
                  />
                </div>
                <SendButton loading={posting} onClick={canPost ? () => void post() : null} />
              </div>
              <FormError error={refusal ?? postError} />
              <span className="text-right text-[13px] text-ink-2">{`Fee ${subunits(story.feeSats)}`}</span>
            </div>
          )}
        </div>
      }
    >
      <article className="flex flex-col gap-4 pt-3 pb-6">
        <h3 className="text-[26px] leading-[1.2] font-medium break-words select-text">{headline}</h3>
        <div className="flex items-center gap-2.5">
          <SeedAvatar seed={story.topic} letter={(topicName ?? story.topic).slice(0, 1).toUpperCase()} />
          <div className="flex min-w-0 flex-col">
            <span className="truncate text-[14px] font-medium">{topicName ?? story.topic}</span>
            {story.txid !== '' && explorer ? (
              <button
                type="button"
                className="text-left text-[13px] text-ink-2 hover:text-ink"
                onClick={() => window.open(explorer.tx(story.txid), '_blank', 'noopener,noreferrer')}
              >
                {meta}
              </button>
            ) : (
              <span className="text-[13px] text-ink-2">{meta}</span>
            )}
          </div>
        </div>
        <div className="h-px bg-line" />
        {text !== '' && (
          <p className="text-[17px] leading-[1.5] break-words whitespace-pre-wrap select-text">{text}</p>
        )}
      </article>
      <section aria-label="Comments" className="-mx-5 flex flex-col gap-5 border-t-8 border-canvas px-5 pt-6 pb-16">
        <h3 className="text-[22px] leading-[1.25] font-medium">{`Comments (${thread.length})`}</h3>
        {!canComment && <Empty>Comments open when the story is in a block.</Empty>}
        <CardError error={loadError} />
        {thread.map(({ comment, depth }, i) => (
          <CommentRow
            key={comment.itemId || `${i}`}
            comment={comment}
            depth={depth}
            onReply={canPay && takes(comment) ? () => setReplyTo(comment) : null}
            onReact={canPay && takes(comment) ? react(comment.itemId, comment.reactions, reload) : null}
            onOpen={open}
          />
        ))}
      </section>
    </Panel>
  );
}

/** The avatar of the active wallet. */
function OwnAvatar() {
  const wallets = useWallets().data;
  const active = wallets?.wallets.find((w) => w.id === wallets.activeWalletId);
  return active ? <WalletAvatar wallet={active} size={32} /> : <span className="size-8 shrink-0" />;
}

function SendButton({ loading, onClick }: { loading: boolean; onClick: (() => void) | null }) {
  return (
    <button
      type="button"
      aria-label="Comment"
      disabled={!onClick || loading}
      onClick={onClick ?? undefined}
      className="flex size-11 shrink-0 items-center justify-center rounded-full bg-ink text-surface enabled:hover:bg-ink/90 disabled:opacity-45"
    >
      {loading ? <Spinner /> : <Icon name="arrowUp" size={20} />}
    </button>
  );
}

/** Floats over the end of the story: the reaction total, the comment count and the link. */
function ActionPill({
  reactions,
  comments,
  onReact,
  onOpen,
}: {
  reactions: Reaction[];
  comments: number;
  onReact: (() => void) | null;
  onOpen: (() => void) | null;
}) {
  const { subunits } = useMoney();
  const total = reactions.reduce((sum, r) => sum + r.feeSats, 0n);
  const top = reactions.reduce<Reaction | null>((best, r) => (best && best.feeSats >= r.feeSats ? best : r), null);
  return (
    <div className="absolute bottom-full left-1/2 mb-4 flex -translate-x-1/2 items-center gap-5 rounded-[24px] bg-canvas px-[18px] py-2.5 text-[14px] whitespace-nowrap">
      <button type="button" disabled={!onReact} onClick={onReact ?? undefined} className="enabled:hover:text-accent">
        {`${top?.emoji ?? reactionEmoji[0]} ${subunits(total)}`}
      </button>
      <span className="flex items-center gap-1.5">
        <Icon name="messageCircle" size={20} />
        {comments}
      </span>
      {onOpen && (
        <button type="button" onClick={onOpen} className="flex items-center gap-1.5 hover:text-accent">
          <Icon name="externalLink" size={20} />
          Open Link
        </button>
      )}
    </div>
  );
}

function CommentRow({
  comment,
  depth,
  onReply,
  onReact,
  onOpen,
}: {
  comment: Comment;
  depth: number;
  onReply: (() => void) | null;
  onReact: ((emoji?: string) => void) | null;
  onOpen: (link: URL) => void;
}) {
  const link = webLink(comment.url);
  const time = comment.pending ? 'Pending' : formatTime(new Date(Number(comment.createTime?.seconds ?? 0n) * 1000));
  return (
    <div className="flex flex-col gap-2" style={{ paddingLeft: replyIndent(depth) }}>
      <div className="flex items-center gap-2.5">
        <SeedAvatar seed={comment.author || comment.itemId} />
        <div className="flex min-w-0 items-center gap-2 whitespace-nowrap">
          {comment.author !== '' && <span className="text-[14px] font-medium">{shortId(comment.author)}</span>}
          <span className="text-[13px] text-ink-2">{time}</span>
        </div>
      </div>
      {comment.replyQuote !== '' && (
        <span className="line-clamp-6 text-[14px] break-words text-ink-2">{`> ${comment.replyQuote}`}</span>
      )}
      {comment.body !== '' && (
        <p className="text-[16px] leading-[1.4] [overflow-wrap:anywhere] whitespace-pre-wrap select-text">{comment.body}</p>
      )}
      {link ? (
        <span>
          <Link label={link.toString()} onClick={() => onOpen(link)} />
        </span>
      ) : (
        comment.url !== '' && <span className="line-clamp-4 text-[14px] break-all text-ink-2">{comment.url}</span>
      )}
      {(comment.reactions.length > 0 || onReact || onReply) && (
        <div className="flex flex-wrap items-center gap-3 text-[14px]">
          <Reactions reactions={comment.reactions} onReact={onReact} />
          {onReact && <Answer label="React" onClick={() => onReact()} />}
          {onReply && <Answer label="Reply" onClick={onReply} />}
        </div>
      )}
    </div>
  );
}

function Answer({ label, onClick }: { label: string; onClick: () => void }) {
  return (
    <button type="button" onClick={onClick} className="text-ink-2 hover:text-ink">
      {label}
    </button>
  );
}

/** The total of each emoji. A tap adds to that emoji. */
function Reactions({ reactions, onReact }: { reactions: Reaction[]; onReact: ((emoji?: string) => void) | null }) {
  const { subunits } = useMoney();
  return reactions.map((r) => (
    <button
      key={r.emoji}
      type="button"
      disabled={!onReact}
      onClick={() => onReact?.(r.emoji)}
      className="rounded-[16px] bg-canvas px-3 py-1.5 text-[14px] text-ink enabled:hover:brightness-95"
    >
      {`${r.emoji} ${subunits(r.feeSats)}`}
    </button>
  ));
}

/** Adds the fee of a new reaction to the total of one emoji. */
function ReactPanel({ reacting, onBack, onClose }: { reacting: Reacting; onBack: () => void; onClose: () => void }) {
  const misc = useBitwindowdClient(MiscService);
  const { ticker, subunits } = useMoney();
  const [emoji, setEmoji] = useState(reacting.emoji);
  const [fee, setFee] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [sending, setSending] = useState(false);
  const estimate = useQuery({
    queryKey: ['l1', 'reaction-fee', reacting.emoji],
    queryFn: () => misc.estimateNewsFee({ action: NewsAction.REACTION, emoji: reacting.emoji }),
    staleTime: Infinity,
  });
  useEffect(() => {
    if (estimate.data) {
      const sats = estimate.data.feeSats;
      setFee((f) => (f === '' ? groupThousands(sats) : f));
    }
  }, [estimate.data]);
  const estimateError = estimate.error ? errorText(estimate.error) : null;
  const feeSats = parseSats(fee) ?? 0;

  const send = async () => {
    const sats = parseSats(fee);
    if (sats === null || sats <= 0) {
      setError((fee.trim() === '' ? estimateError : null) ?? 'The fee must be more than zero.');
      return;
    }
    setSending(true);
    setError(null);
    try {
      await misc.reactNews({ parentId: reacting.itemId, emoji, feeSats: BigInt(sats) });
      onBack();
      await reacting.onSent();
    } catch (err) {
      setError(errorText(err));
      setSending(false);
    }
  };

  return (
    <Panel
      title="React"
      onClose={onClose}
      onBack={onBack}
      busy={sending}
      footer={
        <ReceiptButtons>
          <FormError error={error ?? estimateError} />
          <Button label="Send" loading={sending} onClick={() => void send()} />
        </ReceiptButtons>
      }
    >
      <div className="self-start">
        <PillTabs tabs={reactionEmoji.map((e) => ({ id: e, label: e }))} selected={emoji} onChange={setEmoji} />
      </div>
      <div className="h-2" />
      <NewsFeeRow value={fee} onChange={(v) => setFee(satsField(v))} unit={ticker.subunit} />
      <SumRow label="Total" value={subunits(feeSats)} />
    </Panel>
  );
}
