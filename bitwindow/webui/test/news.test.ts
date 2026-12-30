import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { CoinNewsSchema, CommentSchema, TopicSchema } from '@/gen/misc/v1/misc_pb';
import {
  commentThread,
  headlineEnd,
  importFromText,
  noStoriesText,
  parseTopicLine,
  refusedLineTexts,
  splitHeadline,
  storyBody,
  storyLine,
  storyText,
  topicError,
} from '@/lib/news';

const topic = (id: string, name: string) => create(TopicSchema, { topic: id, name, retentionDays: 7, confirmed: true });

describe('the headline', () => {
  it('ends at the first line break', () => {
    expect(headlineEnd('Title\nbody')).toBe(5);
    expect(storyBody('Title\r\nbody')).toBe('body');
  });

  it('ends at 64 bytes without a split character', () => {
    const text = `${'a'.repeat(62)}éé`;
    expect(headlineEnd(text)).toBe(63);
  });
});

describe('topics', () => {
  it('reads a topic line', () => {
    expect(parseTopicLine(' 7{A1A1A1A1}US Weekly ')).toEqual({ retentionDays: 7, topic: 'a1a1a1a1', name: 'US Weekly' });
    expect(parseTopicLine('7{zz}x')).toBeNull();
  });

  it('checks a new topic', () => {
    expect(topicError('a1a1a1a1', 'Name', 7)).toBeNull();
    expect(topicError('a1', 'Name', 7)).toBe('Identifier must be exactly 8 hex characters');
    expect(topicError('a1a1a1a1', 'Name', 300)).toBe('Retention days must be between 0 and 255 (0 = infinite)');
  });

  it('sorts an import', () => {
    const listed = new Set(['a1a1a1a1']);
    const chain = topic('b1b1b1b1', 'On chain');
    const plan = importFromText(
      '7{a1a1a1a1}US Weekly\n7{b1b1b1b1}On chain\n7{c1c1c1c1}New\n7{c1c1c1c1}New again\nnot a line\n',
      (t) => listed.has(t),
      (t) => (t === chain.topic ? chain : undefined),
    );
    expect(plan.listed).toBe(1);
    expect(plan.free.map((f) => f.topic.topic)).toEqual(['b1b1b1b1']);
    expect(plan.toCreate.map((c) => c.where)).toEqual(['Line 3 (c1c1c1c1)']);
    expect(plan.refused).toEqual([{ where: 'Line 5', reason: 'Invalid URL format. Expected: {days}{identifier}Name' }]);
  });

  it('shows three refused lines and counts the others', () => {
    const refused = Array.from({ length: 5 }, (_, i) => ({ where: `Line ${i + 1}`, reason: 'bad' }));
    expect(refusedLineTexts(refused)).toEqual(['Line 1: bad', 'Line 2: bad', 'Line 3: bad', '2 more lines failed.']);
  });
});

describe('stories', () => {
  it('threads replies under their parent, by fee', () => {
    const c = (itemId: string, parentId: string, feeSats: bigint) => create(CommentSchema, { itemId, parentId, feeSats });
    const thread = commentThread('root', [c('a', 'root', 1n), c('b', 'root', 5n), c('a1', 'a', 2n)]);
    expect(thread.map((t) => [t.comment.itemId, t.depth])).toEqual([
      ['b', 0],
      ['a', 0],
      ['a1', 1],
    ]);
  });

  it('names the outdated stories when no current story shows', () => {
    const news = [create(CoinNewsSchema, { topic: 'a1a1a1a1', outdated: true })];
    expect(noStoriesText(news, [topic('a1a1a1a1', 'US Weekly')], ['a1a1a1a1'], true)).toBe(
      'No stories in the last 7 days. 1 older story is outdated.',
    );
  });
});

describe('splitHeadline', () => {
  it('ends the headline after the first sentence', () => {
    expect(splitHeadline('How do I deposit? Whenever I try it fails. Help.')).toEqual({
      headline: 'How do I deposit?',
      body: 'Whenever I try it fails. Help.',
    });
  });

  it('keeps a point inside a number in the headline', () => {
    expect(splitHeadline('Fees fall to 1.5 sat/vB. More later')).toEqual({ headline: 'Fees fall to 1.5 sat/vB.', body: 'More later' });
  });

  it('makes all the text the headline when no sentence ends', () => {
    expect(splitHeadline('Tokyo exchange adds ECX deposits')).toEqual({ headline: 'Tokyo exchange adds ECX deposits', body: '' });
  });
});

describe('storyText', () => {
  it('joins a headline cut at 64 bytes to its content', () => {
    const typed = 'How do i actually deposit to sidechains on signet ? Whenever i try there is no option.';
    const headline = typed.slice(0, headlineEnd(typed));
    expect(storyText({ headline, content: storyBody(typed), url: '' })).toBe(typed);
  });

  it('puts the line break back after a headline that ended at a line break', () => {
    const typed = 'Headline\nThe body';
    expect(storyText({ headline: 'Headline', content: storyBody(typed), url: '' })).toBe(typed);
  });

  it('leaves out content that is only the link', () => {
    expect(storyText({ headline: 'A link', content: 'https://a.example', url: 'https://a.example' })).toBe('A link');
  });
});

describe('storyLine', () => {
  const sats = (n: bigint) => `${n} sats`;
  const time = { seconds: 1n, nanos: 0 };

  it('adds the fee when it is more than zero', () => {
    const story = create(CoinNewsSchema, { feeSats: 2100n, createTime: time });
    expect(storyLine(story, 'Japan Weekly', '6 h ago', sats)).toBe('Japan Weekly · 6 h ago · 2100 sats');
  });

  it('leaves out a zero fee and the fee of a pending story', () => {
    expect(storyLine(create(CoinNewsSchema, { feeSats: 0n }), 'US Weekly', '2 h ago', sats)).toBe('US Weekly · 2 h ago');
    expect(storyLine(create(CoinNewsSchema, { feeSats: 500n, pending: true }), 'US Weekly', 'Pending', sats)).toBe(
      'US Weekly · Pending',
    );
  });
});
