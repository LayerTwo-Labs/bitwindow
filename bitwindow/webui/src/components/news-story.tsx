'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useEffect, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Field } from '@/components/modern/field';
import { Panel } from '@/components/modern/page';
import {
  Button,
  CardError,
  Empty,
  FormError,
  GroupTitle,
  IconCircle,
  Link,
  PillTabs,
  SumRow,
} from '@/components/modern/parts';
import { ReceiptButtons } from '@/components/modern/receipt';
import { openStoryLink, StoryLinkWarning } from '@/components/news-parts';
import { cx } from '@/components/ui';
import { type CoinNews, type Comment, MiscService, NewsAction, type Reaction } from '@/gen/misc/v1/misc_pb';
import { useExplorer } from '@/lib/core-network';
import { formatTime, groupThousands, shortId } from '@/lib/format';
import { paymentInMode } from '@/lib/mode';
import { commentThread, parseSats, reactionEmoji, storyKey, storyMeta, storyTime, topicLabel, webLink } from '@/lib/news';
import { overviewKeys, useNews } from '@/lib/overview-queries';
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
        <input
          inputMode="decimal"
          value={value}
          placeholder={placeholder}
          spellCheck={false}
          onChange={(e) => onChange(e.target.value)}
          className="min-w-0 flex-1 bg-transparent text-right text-ink outline-none placeholder:text-ink-2"
        />
        {value !== '' && <span>{unit}</span>}
      </label>
      {detail && <span className="pt-1 text-[14px] leading-[1.25] text-ink-2">{detail}</span>}
    </div>
  );
}

type Reacting = { itemId: string; reactions: Reaction[]; emoji: string; onSent: () => Promise<void> };

/** One story from the news list, by its storyKey, with its comments. */
export function StoryPanel({ storyKey: key, onClose }: { storyKey: string; onClose: () => void }) {
  const news = useNews();
  const [reacting, setReacting] = useState<Reacting | null>(null);
  const story = news.news.find((n) => n.itemId === key || storyKey(n) === key);
  if (!story) {
    return (
      <Panel title="Story" onClose={onClose}>
        <Empty>{news.loading ? 'Loading…' : 'This story is not in the news list.'}</Empty>
      </Panel>
    );
  }
  if (reacting) {
    return (
      <ReactPanel
        key={`${reacting.itemId}:${reacting.emoji}`}
        reacting={reacting}
        onBack={() => setReacting(null)}
        onClose={onClose}
      />
    );
  }
  const topic = news.topics.find((t) => t.topic === story.topic);
  return (
    <Story
      story={story}
      topicName={topic ? topicLabel(topic, news.topics) : null}
      onReact={setReacting}
      onClose={onClose}
    />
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
  const { ticker, subunits } = useMoney();
  const explorer = useExplorer();
  const canComment = story.itemId !== '';
  const canPay = canComment && paymentInMode('news');
  const commentsKey = [...overviewKeys.comments, story.itemId];
  const comments = useQuery({
    queryKey: commentsKey,
    queryFn: () => misc.listComments({ itemId: story.itemId }),
    enabled: canComment,
  });
  const thread = commentThread(story.itemId, comments.data?.comments ?? []);
  const loadError = comments.error ? errorText(comments.error) : comments.data?.indexerError || null;
  const reload = () => queryClient.invalidateQueries({ queryKey: commentsKey });
  const [replyTo, setReplyTo] = useState<Comment | null>(null);
  const [body, setBody] = useState('');
  const [fee, setFee] = useState(() => groupThousands(story.feeSats));
  const [posting, setPosting] = useState(false);
  const [postError, setPostError] = useState<string | null>(null);
  const [warn, setWarn] = useState<URL | null>(null);
  const link = webLink(story.url);
  const length = [...body.trim()].length;
  const feeSats = parseSats(fee);
  const min = Number(story.feeSats);
  const refusal =
    body.trim() === ''
      ? null
      : feeSats === null || feeSats < min
        ? `The fee must be ${subunits(min)} or more.`
        : length > story.maxCommentChars
          ? 'The comment is longer than the story.'
          : null;
  const canPost = body.trim() !== '' && refusal === null && !posting;
  const takes = (c: Comment) => !c.pending && c.itemId !== '';
  const react = (itemId: string, reactions: Reaction[], onSent: () => Promise<void>) => (emoji?: string) =>
    onReact({ itemId, reactions, emoji: emoji ?? reactionEmoji[0], onSent });
  const open = (url: URL) => openStoryLink(url, () => setWarn(url));

  const post = async () => {
    if (!canPost || feeSats === null) {
      return;
    }
    setPosting(true);
    setPostError(null);
    try {
      await misc.commentNews({
        parentId: replyTo?.itemId ?? story.itemId,
        body: body.trim(),
        feeSats: BigInt(feeSats),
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

  const error = refusal ?? postError;
  if (warn) {
    return <StoryLinkWarning link={warn} onClose={() => setWarn(null)} />;
  }
  return (
    <Panel
      title="Story"
      onClose={onClose}
      busy={posting}
      footer={
        !canPay && !link ? undefined : (
          <ReceiptButtons>
            <FormError error={error} />
            {canPay && <Button label="Comment" loading={posting} onClick={canPost ? () => void post() : null} />}
            {link && <Button label="Open Link" secondary onClick={() => open(link)} />}
          </ReceiptButtons>
        )
      }
    >
      <h3 className="line-clamp-[8] text-[22px] leading-[1.25] break-words select-text">{story.headline}</h3>
      <p className="mt-1 line-clamp-3 text-[14px] leading-[1.25] text-ink-2">
        {storyMeta(story, topicName, storyTime(story, formatTime))}
      </p>
      <div className="mt-2 flex flex-col">
        {story.content !== '' && story.content.trim() !== story.url.trim() && (
          <p className="text-[16px] leading-[1.25] break-words whitespace-pre-wrap select-text">{story.content}</p>
        )}
        {story.url !== '' && <p className="line-clamp-[8] text-[14px] leading-[1.25] break-all text-ink-2">{story.url}</p>}
      </div>
      <SumRow label="Fee" value={subunits(story.feeSats)} />
      {story.txid !== '' && (
        <button
          type="button"
          className="text-left"
          disabled={!explorer}
          onClick={() =>
            explorer && window.open(explorer.tx(story.txid), '_blank', 'noopener,noreferrer')
          }
        >
          <SumRow label="Transaction" value={shortId(story.txid)} />
        </button>
      )}
      {canComment && (
        <Reactions
          reactions={story.reactions}
          onReact={
            canPay ? react(story.itemId, story.reactions, () => queryClient.invalidateQueries({ queryKey: overviewKeys.news })) : null
          }
          withAdd={canPay}
        />
      )}
      <GroupTitle>{`Comments (${thread.length})`}</GroupTitle>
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
      {canPay && (
        <div className="flex flex-col pt-2">
          {replyTo && (
            <div className="flex items-center gap-2">
              <span className="min-w-0 flex-1 text-[14px]">{`Reply to the comment of ${subunits(replyTo.feeSats)}`}</span>
              <Link label="Cancel" onClick={() => setReplyTo(null)} />
            </div>
          )}
          <Field
            value={body}
            onChange={setBody}
            placeholder="Comment"
            lines={2}
            autoFocus={replyTo !== null}
            detail={length === 0 ? undefined : `${length} / ${story.maxCommentChars}`}
          />
          <NewsFeeRow value={fee} onChange={(v) => setFee(satsField(v))} unit={ticker.subunit} />
        </div>
      )}
    </Panel>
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
  const { ticker } = useMoney();
  const link = webLink(comment.url);
  const time = comment.pending ? 'Pending' : formatTime(new Date(Number(comment.createTime?.seconds ?? 0n) * 1000));
  return (
    <div className="flex items-start gap-3 py-[9px]" style={{ paddingLeft: replyIndent(depth) }}>
      <IconCircle icon="messageCircle" accent={comment.pending} />
      <div className="flex min-w-0 flex-1 flex-col text-[16px] leading-[1.25]">
        {comment.replyQuote !== '' && (
          <span className="line-clamp-6 text-[14px] break-words text-ink-2">{`> ${comment.replyQuote}`}</span>
        )}
        {comment.body !== '' && <span className="break-words whitespace-pre-wrap select-text">{comment.body}</span>}
        {link ? (
          <span>
            <Link label={link.toString()} onClick={() => onOpen(link)} />
          </span>
        ) : (
          comment.url !== '' && <span className="line-clamp-4 text-[14px] break-all text-ink-2">{comment.url}</span>
        )}
        <span className="flex flex-wrap items-center text-[14px] text-ink-2">
          <span>{time}</span>
          {onReply && <Answer label="Reply" onClick={onReply} />}
          {onReact && <Answer label="React" onClick={() => onReact()} />}
        </span>
        {comment.reactions.length > 0 && <Reactions reactions={comment.reactions} onReact={onReact} />}
      </div>
      <div className="flex shrink-0 flex-col items-end text-[16px] leading-[1.25]">
        <span>{groupThousands(comment.feeSats)}</span>
        <span className="text-[14px] text-ink-2">{ticker.subunit}</span>
      </div>
    </div>
  );
}

function Answer({ label, onClick }: { label: string; onClick: () => void }) {
  return (
    <>
      <span>{' · '}</span>
      <button type="button" onClick={onClick} className="py-1 hover:text-ink">
        {label}
      </button>
    </>
  );
}

/** The total of each emoji. A tap adds to that emoji. */
function Reactions({
  reactions,
  onReact,
  withAdd = false,
}: {
  reactions: Reaction[];
  onReact: ((emoji?: string) => void) | null;
  withAdd?: boolean;
}) {
  const { subunits } = useMoney();
  const pill = (label: string, emoji?: string) => (
    <button
      key={label}
      type="button"
      disabled={!onReact}
      onClick={() => onReact?.(emoji)}
      className={cx('rounded-[16px] bg-canvas px-3 py-1.5 text-[14px]', !onReact && 'opacity-45')}
    >
      {label}
    </button>
  );
  return (
    <div className="flex flex-wrap gap-2 py-1">
      {reactions.map((r) => pill(`${r.emoji} ${subunits(r.feeSats)}`, r.emoji))}
      {withAdd && pill('Add a Reaction')}
    </div>
  );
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
  const total = Number(reacting.reactions.find((r) => r.emoji === emoji)?.feeSats ?? 0n);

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
      <SumRow label="Total" value={`${emoji} ${subunits(total)} → ${subunits(total + feeSats)}`} />
    </Panel>
  );
}
