'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useEffect, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { ExternalLinkIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { LinkButton, LinkOrText, StoryLink, TextArea, useMoney } from '@/components/news-parts';
import { Button, cx, InlineError, TextInput } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { type CoinNews, type Comment, MiscService, NewsAction, type Reaction } from '@/gen/misc/v1/misc_pb';
import { explorerTxUrl } from '@/lib/checks';
import { formatTime, groupThousands } from '@/lib/format';
import { useExplorer } from '@/lib/network-queries';
import { commentThread, parseSats, reactionEmoji, storyKey, storyMeta, storyTime, topicLabel, webLink } from '@/lib/news';
import { overviewKeys, useNews } from '@/lib/overview-queries';
import { useBitwindowdClient } from '@/lib/rpc';

const maxReplyIndent = 4;

function replyIndent(depth: number): number {
  return 24 * Math.min(depth, maxReplyIndent);
}

function satsField(text: string): string {
  const sats = parseSats(text);
  return sats === null ? text : groupThousands(sats);
}

/** One story with its comments and reactions, and a form to comment. */
export function StoryDialog({ storyKey: key, onClose }: { storyKey: string; onClose: () => void }) {
  const news = useNews();
  const story = news.news.find((n) => n.itemId === key || storyKey(n) === key);
  const topic = story ? news.topics.find((t) => t.topic === story.topic) : undefined;
  return (
    <Dialog title="Coin News" className="w-[960px]" onClose={onClose} onSubmit={() => {}}>
      {story ? (
        <StoryPage story={story} topicName={topic ? topicLabel(topic, news.topics) : null} />
      ) : (
        <div className="text-[13px]">This story is not in the news list.</div>
      )}
    </Dialog>
  );
}

type Reacting = { itemId: string; emoji: string; request: number };

function StoryPage({ story, topicName }: { story: CoinNews; topicName: string | null }) {
  const misc = useBitwindowdClient(MiscService);
  const queryClient = useQueryClient();
  const { subunits } = useMoney();
  const canComment = story.itemId !== '';
  const comments = useQuery({
    queryKey: [...overviewKeys.comments, story.itemId],
    queryFn: () => misc.listComments({ itemId: story.itemId }),
    enabled: canComment,
  });
  const thread = commentThread(story.itemId, comments.data?.comments ?? []);
  const indexerError = comments.data?.indexerError;
  const loadError = comments.error ? errorText(comments.error) : indexerError || null;
  const [replyTo, setReplyTo] = useState<Comment | null>(null);
  const [reacting, setReacting] = useState<Reacting | null>(null);
  const [requests, setRequests] = useState(0);
  const openReaction = (itemId: string, emoji?: string) => {
    setRequests(requests + 1);
    setReacting({ itemId, emoji: emoji ?? reactionEmoji[0], request: requests + 1 });
  };
  const reloadComments = () => queryClient.invalidateQueries({ queryKey: [...overviewKeys.comments, story.itemId] });
  const takes = (c: Comment) => !c.pending && c.itemId !== '';
  const link = webLink(story.url);
  const explorer = useExplorer();

  return (
    <div className="flex max-h-[640px] min-h-0 flex-col">
      <div className="flex min-h-0 flex-1 flex-col gap-4 overflow-y-auto">
        <div className="flex flex-col gap-1">
          <div className="text-[22px] leading-[28px] font-semibold break-words select-text">{story.headline}</div>
          <div className="text-[13px] text-ink-2">
            {`${subunits(story.feeSats)} · ${storyMeta(story, topicName, storyTime(story, formatTime))}`}
            {story.txid.length > 8 && (
              <>
                {' · txid '}
                {explorer ? (
                  <a
                    href={explorerTxUrl(story.txid, explorer.network, explorer.host)}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="text-accent hover:underline"
                  >
                    {`${story.txid.slice(0, 4)}…${story.txid.slice(-4)}`}
                  </a>
                ) : (
                  `${story.txid.slice(0, 4)}…${story.txid.slice(-4)}`
                )}
              </>
            )}
          </div>
          {link ? (
            <div className="flex min-w-0 items-center gap-1.5 text-[14px]">
              <ExternalLinkIcon size={14} className="shrink-0 text-ink-2" />
              <StoryLink link={link} />
            </div>
          ) : (
            <LinkOrText url={story.url} className="text-[13px]" />
          )}
        </div>
        {story.content !== '' && story.content.trim() !== story.url.trim() && (
          <div className="text-[15px] break-words whitespace-pre-wrap select-text">{story.content}</div>
        )}
        {canComment && (
          <div className="flex flex-wrap gap-2">
            {story.reactions.map((r) => (
              <Button key={r.emoji} variant="secondary" onClick={() => openReaction(story.itemId, r.emoji)}>
                {`${r.emoji} ${subunits(r.feeSats)}`}
              </Button>
            ))}
            <Button variant="secondary" onClick={() => openReaction(story.itemId)}>
              + Add a reaction
            </Button>
          </div>
        )}
        {reacting?.itemId === story.itemId && (
          <ReactionForm
            key={reacting.request}
            itemId={story.itemId}
            reactions={story.reactions}
            emoji={reacting.emoji}
            onClose={() => setReacting(null)}
            onSent={() => setReacting(null)}
          />
        )}
        <div className="h-px shrink-0 bg-line" />
        <div className="flex items-center">
          <div className="flex-1 text-[15px] font-semibold">{`Comments (${thread.length})`}</div>
          <div className="text-[12px] text-ink-2">sorted by fee</div>
        </div>
        {!canComment && <div className="text-[13px] text-ink-2">Comments open when the story is in a block.</div>}
        {loadError && <InlineError>{loadError}</InlineError>}
        <div className="flex flex-col">
          {thread.map(({ comment, depth }, i) => (
            <div key={comment.itemId || `${i}`}>
              <CommentRow
                comment={comment}
                depth={depth}
                divided={i > 0}
                onReply={takes(comment) ? () => setReplyTo(comment) : null}
                onReact={takes(comment) ? (emoji) => openReaction(comment.itemId, emoji) : null}
              />
              {reacting?.itemId === comment.itemId && (
                <div style={{ paddingLeft: replyIndent(depth) }}>
                  <ReactionForm
                    key={reacting.request}
                    itemId={comment.itemId}
                    reactions={comment.reactions}
                    emoji={reacting.emoji}
                    onClose={() => setReacting(null)}
                    onSent={async () => {
                      setReacting(null);
                      await reloadComments();
                    }}
                  />
                </div>
              )}
            </div>
          ))}
        </div>
      </div>
      {canComment && (
        <div className="mt-4 border-t border-line pt-4">
          <Composer
            story={story}
            replyTo={replyTo}
            onCancelReply={() => setReplyTo(null)}
            onPosted={async () => {
              setReplyTo(null);
              await reloadComments();
            }}
          />
        </div>
      )}
    </div>
  );
}

function CommentRow({
  comment,
  depth,
  divided,
  onReply,
  onReact,
}: {
  comment: Comment;
  depth: number;
  divided: boolean;
  onReply: (() => void) | null;
  onReact: ((emoji?: string) => void) | null;
}) {
  const { subunits } = useMoney();
  const link = webLink(comment.url);
  return (
    <div className={cx('flex flex-col gap-1 py-3', divided && 'border-t border-sunken')} style={{ paddingLeft: replyIndent(depth) }}>
      <div className="flex flex-wrap items-center gap-1.5 text-[12px] text-ink-2">
        <span>
          <span className="font-semibold text-ink">{subunits(comment.feeSats)}</span>
          {` · ${comment.pending ? 'Pending' : formatTime(new Date(Number(comment.createTime?.seconds ?? 0n) * 1000))}`}
        </span>
        {onReply && <LinkButton onClick={onReply}>Reply</LinkButton>}
        {onReact && <LinkButton onClick={() => onReact()}>React</LinkButton>}
      </div>
      {comment.replyQuote !== '' && (
        <div className="text-[14px] break-words whitespace-pre-wrap text-ink-2 select-text">{`> ${comment.replyQuote}`}</div>
      )}
      {comment.body !== '' && <div className="text-[14px] break-words whitespace-pre-wrap select-text">{comment.body}</div>}
      {link ? <StoryLink link={link} className="text-[14px]" /> : <LinkOrText url={comment.url} className="text-[14px]" />}
      {comment.reactions.length > 0 && (
        <div className="flex flex-wrap gap-1.5 pt-1">
          {comment.reactions.map((r) => (
            <Button
              key={r.emoji}
              variant="secondary"
              className="h-7 px-2.5 text-[12px]"
              disabled={!onReact}
              onClick={() => onReact?.(r.emoji)}
            >
              {`${r.emoji} ${subunits(r.feeSats)}`}
            </Button>
          ))}
        </div>
      )}
    </div>
  );
}

function Composer({
  story,
  replyTo,
  onCancelReply,
  onPosted,
}: {
  story: CoinNews;
  replyTo: Comment | null;
  onCancelReply: () => void;
  onPosted: () => Promise<void>;
}) {
  const misc = useBitwindowdClient(MiscService);
  const { ticker, subunits } = useMoney();
  const walletPassword = useWalletPassword('comment-password');
  const [body, setBody] = useState('');
  const [fee, setFee] = useState(() => groupThousands(story.feeSats));
  const [posting, setPosting] = useState(false);
  const [postError, setPostError] = useState<string | null>(null);
  const length = [...body.trim()].length;
  const feeSats = parseSats(fee);
  const min = Number(story.feeSats);
  let refusal: string | null = null;
  if (feeSats === null || feeSats < min) {
    refusal = `The fee must be ${subunits(min)} or more.`;
  } else if (length > story.maxCommentChars) {
    refusal = 'The comment is longer than the story.';
  }
  const shownRefusal = body.trim() === '' ? null : refusal;

  const post = async () => {
    if (feeSats === null || refusal !== null || body.trim() === '') {
      return;
    }
    setPosting(true);
    setPostError(null);
    try {
      await misc.commentNews(
        {
          parentId: replyTo?.itemId ?? story.itemId,
          body: body.trim(),
          feeSats: BigInt(feeSats),
          rootId: replyTo ? story.itemId : '',
        },
        walletPassword.take(),
      );
      setBody('');
      await onPosted();
    } catch (err) {
      setPostError(errorText(err));
    } finally {
      setPosting(false);
    }
  };

  return (
    <div className="flex flex-col gap-2.5">
      {replyTo && (
        <div className="flex items-center gap-2 text-[13px]">
          <span className="min-w-0">{`Reply to the comment of ${subunits(replyTo.feeSats)}`}</span>
          <LinkButton onClick={onCancelReply}>Cancel</LinkButton>
        </div>
      )}
      <TextArea id="comment-body" value={body} onChange={setBody} placeholder="Comment" rows={3} />
      <div className="flex flex-wrap items-center gap-2.5">
        <label htmlFor="comment-fee" className="text-[13px] font-semibold">
          Fee
        </label>
        <TextInput
          id="comment-fee"
          inputMode="numeric"
          value={fee}
          onChange={(e) => setFee(satsField(e.target.value))}
          className="w-[160px]"
          trailing={<span className="text-[12px] text-ink-2">{ticker.subunit}</span>}
        />
        <div className="flex-1" />
        <span className={cx('text-[12px] text-ink-2', length > story.maxCommentChars && 'font-semibold')}>
          {`${length} / ${story.maxCommentChars}`}
        </span>
        <Button busy={posting} disabled={body.trim() === '' || refusal !== null} onClick={post}>
          Comment
        </Button>
      </div>
      {walletPassword.field}
      {shownRefusal && <InlineError>{shownRefusal}</InlineError>}
      {postError && <InlineError>{postError}</InlineError>}
    </div>
  );
}

/** Adds the fee of a new reaction to the total of one emoji on a story or a comment. */
function ReactionForm({
  itemId,
  reactions,
  emoji: firstEmoji,
  onClose,
  onSent,
}: {
  itemId: string;
  reactions: Reaction[];
  emoji: string;
  onClose: () => void;
  onSent: () => void | Promise<void>;
}) {
  const misc = useBitwindowdClient(MiscService);
  const { ticker, subunits } = useMoney();
  const walletPassword = useWalletPassword(`reaction-password-${itemId}`);
  const [emoji, setEmoji] = useState(firstEmoji);
  const [fee, setFee] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [estimateError, setEstimateError] = useState<string | null>(null);
  const [sending, setSending] = useState(false);
  const estimate = useQuery({
    queryKey: ['l1', 'reaction-fee', firstEmoji],
    queryFn: () => misc.estimateNewsFee({ action: NewsAction.REACTION, emoji: firstEmoji }),
    staleTime: Infinity,
  });
  useEffect(() => {
    if (estimate.data) {
      const sats = estimate.data.feeSats;
      setFee((f) => (f === '' ? groupThousands(sats) : f));
    }
  }, [estimate.data]);
  useEffect(() => {
    if (estimate.error) {
      const text = errorText(estimate.error);
      setEstimateError(text);
      setError(text);
    }
  }, [estimate.error]);
  const feeSats = parseSats(fee) ?? 0;
  const total = Number(reactions.find((r) => r.emoji === emoji)?.feeSats ?? 0n);

  const send = async () => {
    const sats = parseSats(fee);
    if (sats === null || sats <= 0) {
      setError((fee.trim() === '' ? estimateError : null) ?? 'The fee must be more than zero.');
      return;
    }
    setSending(true);
    try {
      await misc.reactNews({ parentId: itemId, emoji, feeSats: BigInt(sats) }, walletPassword.take());
      await onSent();
    } catch (err) {
      setError(errorText(err));
    } finally {
      setSending(false);
    }
  };

  return (
    <div className="flex flex-col gap-2">
      <div className="flex gap-1">
        {reactionEmoji.map((e) => (
          <Button
            key={e}
            variant={e === emoji ? 'primary' : 'secondary'}
            aria-pressed={e === emoji}
            className="h-8 px-3"
            onClick={() => setEmoji(e)}
          >
            {e}
          </Button>
        ))}
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <label htmlFor={`reaction-fee-${itemId}`} className="text-[13px] font-semibold">
          Fee
        </label>
        <TextInput
          id={`reaction-fee-${itemId}`}
          inputMode="numeric"
          value={fee}
          onChange={(e) => setFee(satsField(e.target.value))}
          className="w-[160px]"
          trailing={<span className="text-[12px] text-ink-2">{ticker.subunit}</span>}
        />
        <span className="min-w-0 text-[13px] font-semibold">{`${emoji} ${subunits(total)} → ${subunits(total + feeSats)}`}</span>
        <Button busy={sending} onClick={send}>
          Send
        </Button>
        <Button variant="secondary" onClick={onClose}>
          Cancel
        </Button>
      </div>
      {walletPassword.field}
      {error && <InlineError>{error}</InlineError>}
    </div>
  );
}
