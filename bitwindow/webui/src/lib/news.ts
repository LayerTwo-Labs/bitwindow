import type { CoinNews, Comment, Topic } from '@/gen/misc/v1/misc_pb';

/** The kinds of a story, by the number that the chain holds. */
export const storyKinds: [number, string][] = [
  [0, 'Link'],
  [1, 'Text'],
  [2, 'Ask'],
  [3, 'Show'],
  [4, 'Poll'],
  [5, 'Job'],
];

export const reactionEmoji = ['👍', '👎', '💯', '😂', '🔥'];

export const headlineMaxBytes = 64;

/** The topic, the kind, the NSFW mark and the date of a story, in one line. A link has no kind name. */
export function storyMeta(news: CoinNews, topicName: string | null, date: string): string {
  const kind = news.subtype === 0 ? null : (storyKinds.find(([n]) => n === news.subtype)?.[1] ?? null);
  return [topicName, kind, news.nsfw ? 'NSFW' : null, date].filter((part) => part !== null).join(' · ');
}

/** The meta line of a story row: storyMeta, then the fee when it is more than zero. A pending story has no fee. */
export function storyLine(news: CoinNews, topicName: string, age: string, sats: (sats: bigint) => string): string {
  const meta = storyMeta(news, topicName, age);
  return !news.pending && news.feeSats > 0n ? `${meta} · ${sats(news.feeSats)}` : meta;
}

/** The time of a story by format, or "Pending" for a story in the mempool. */
export function storyTime(news: { pending: boolean; createTime?: { seconds: bigint } }, format: (time: Date) => string): string {
  return news.pending ? 'Pending' : format(new Date(Number(news.createTime?.seconds ?? 0n) * 1000));
}

/** The key of a story: its outpoint, which its block does not change. */
export function storyKey(news: CoinNews): string {
  return news.txid ? `${news.txid}:${news.vout}` : news.itemId;
}

/** The name of topic, with its identifier first when another topic has the same name. */
export function topicLabel(topic: Topic, topics: Topic[]): string {
  return topics.some((t) => t.topic !== topic.topic && t.name === topic.name) ? `${topic.topic} · ${topic.name}` : topic.name;
}

export function topicItemLabel(topic: Topic, topics: Topic[]): string {
  return topic.confirmed ? topicLabel(topic, topics) : `${topicLabel(topic, topics)} (pending)`;
}

/** The topics that hidden does not hold. */
export function shownTopics(topics: Topic[], hidden: string[]): string[] {
  return topics.filter((t) => !hidden.includes(t.topic)).map((t) => t.topic);
}

/** hidden with topic taken out when it holds it, else added. */
export function toggleHidden(hidden: string[], topic: string): string[] {
  return hidden.includes(topic) ? hidden.filter((t) => t !== topic) : [...hidden, topic];
}

/** The hidden topics in storage. No saved list, or a list that does not read, hides no topic. */
export function decodeHiddenTopics(saved: string | null): string[] {
  if (!saved) {
    return [];
  }
  try {
    const decoded: unknown = JSON.parse(saved);
    return Array.isArray(decoded) ? decoded.filter((t): t is string => typeof t === 'string') : [];
  } catch {
    return [];
  }
}

/** The text of a story list that shows no current story of topicIds. Empty before the first read. */
export function noStoriesText(news: CoinNews[], topics: Topic[], topicIds: string[], read: boolean): string {
  if (!read) {
    return '';
  }
  if (topicIds.length === 0) {
    return 'Select a topic to show its stories.';
  }
  const outdated = news.filter((story) => story.outdated && topicIds.includes(story.topic)).length;
  if (outdated === 0) {
    return 'No stories yet.';
  }
  const older = `${outdated} older ${outdated === 1 ? 'story is' : 'stories are'} outdated.`;
  const days = topicIds.length === 1 ? topics.find((t) => t.topic === topicIds[0])?.retentionDays : undefined;
  if (days === undefined || days <= 0) {
    return `No current stories. ${older}`;
  }
  return `No stories in the last ${days} ${days === 1 ? 'day' : 'days'}. ${older}`;
}

/** The comments of story rootId as a thread: each reply under its parent, siblings by fee, the highest first. */
export function commentThread(rootId: string, comments: Comment[]): { comment: Comment; depth: number }[] {
  const ids = new Set(comments.map((c) => c.itemId));
  const replies = new Map<string, Comment[]>();
  for (const c of comments) {
    const parent = ids.has(c.parentId) ? c.parentId : rootId;
    replies.set(parent, [...(replies.get(parent) ?? []), c]);
  }
  const out: { comment: Comment; depth: number }[] = [];
  const add = (parent: string, depth: number) => {
    const sorted = [...(replies.get(parent) ?? [])].sort((a, b) => (b.feeSats > a.feeSats ? 1 : b.feeSats < a.feeSats ? -1 : 0));
    for (const comment of sorted) {
      out.push({ comment, depth });
      add(comment.itemId, depth + 1);
    }
  };
  add(rootId, 0);
  return out;
}

const encoder = new TextEncoder();

/** The end of the headline: the first line break, or the last whole character in 64 bytes. */
export function headlineEnd(text: string): number {
  let bytes = 0;
  let index = 0;
  for (const char of text) {
    if (char === '\n' || char === '\r') {
      return index;
    }
    const size = encoder.encode(char).length;
    if (bytes + size > headlineMaxBytes) {
      return index;
    }
    bytes += size;
    index += char.length;
  }
  return index;
}

/** The text after the headline, without the line break that ends the headline. */
export function storyBody(text: string): string {
  const rest = text.slice(headlineEnd(text));
  for (const lineBreak of ['\r\n', '\n', '\r']) {
    if (rest.startsWith(lineBreak)) {
      return rest.slice(lineBreak.length);
    }
  }
  return rest;
}

/** The text that the author typed: the headline, then the content. A headline that headlineEnd cut at 64 bytes runs on without a line break. */
export function storyText(news: { headline: string; content: string; url: string }): string {
  const content = news.content.trim() === news.url.trim() ? '' : news.content;
  if (content === '') {
    return news.headline;
  }
  const [first] = content;
  const cut = encoder.encode(news.headline).length + encoder.encode(first).length > headlineMaxBytes;
  return cut ? `${news.headline}${content}` : `${news.headline}\n${content}`;
}

/** text split after its first sentence. Text with no sentence end is all headline. */
export function splitHeadline(text: string): { headline: string; body: string } {
  const end = /[.!?](\s|$)/.exec(text);
  if (!end) {
    return { headline: text.trim(), body: '' };
  }
  const at = end.index + 1;
  return { headline: text.slice(0, at).trim(), body: text.slice(at).trim() };
}

/** The web address of link, or null when it is not an http or https address. */
export function webLink(link: string): URL | null {
  try {
    const url = new URL(link.trim());
    return (url.protocol === 'http:' || url.protocol === 'https:') && url.host ? url : null;
  } catch {
    return null;
  }
}

export const topicNameCharacters = 20;
const topicNameBytes = 64;

/** Why a new topic is not valid, or null when it is. */
export function topicError(topic: string, name: string, retentionDays: number | null): string | null {
  if (topic.length !== 8) {
    return 'Identifier must be exactly 8 hex characters';
  }
  if (!/^[0-9A-Fa-f]+$/.test(topic)) {
    return 'Identifier must contain only valid hex characters (0-9, A-F)';
  }
  if (name.trim() === '') {
    return 'Enter a name';
  }
  if ([...name].length > topicNameCharacters) {
    return `Name must be ${topicNameCharacters} characters or less`;
  }
  const bytes = encoder.encode(name).length;
  if (bytes > topicNameBytes) {
    return `Name must be ${topicNameBytes} bytes or less. It is ${bytes} bytes now. An emoji takes 4 bytes or more.`;
  }
  if (retentionDays === null || retentionDays < 0 || retentionDays > 255) {
    return 'Retention days must be between 0 and 255 (0 = infinite)';
  }
  return null;
}

export type TopicLine = { retentionDays: number; topic: string; name: string };

export const topicLineFormatError = 'Invalid URL format. Expected: {days}{identifier}Name';

/** A topic in the export form {days}{identifier}Name, or null when line is not one. */
export function parseTopicLine(line: string): TopicLine | null {
  const match = /^(\d+)\{([a-fA-F0-9]{8})\}(.+)$/.exec(line.trim());
  if (!match) {
    return null;
  }
  return { retentionDays: Number(match[1]), topic: match[2].toLowerCase(), name: match[3].trim() };
}

export function topicLineText(topic: { retentionDays: number; topic: string; name: string }): string {
  return `${topic.retentionDays}{${topic.topic}}${topic.name}`;
}

/** The retention of a typed field. An empty field is 7 days. */
export function retentionDays(text: string): number | null {
  const trimmed = text.trim();
  if (trimmed === '') {
    return 7;
  }
  return /^-?\d+$/.test(trimmed) ? Number(trimmed) : null;
}

/** Sats of a typed "1 000" sats field, or null when the text is no whole number. */
export function parseSats(text: string): number | null {
  const digits = text.replace(/\s/g, '');
  return /^\d+$/.test(digits) ? Number(digits) : null;
}

/** The creation error of line: the rules for a new topic. Any name is valid in a line itself. */
export function lineError(line: TopicLine): string | null {
  return topicError(line.topic, line.name, line.retentionDays);
}

export function topicDaysText(line: TopicLine): string {
  return line.retentionDays === 0 ? 'kept forever' : `${line.retentionDays} days`;
}

export type ImportLine = { where: string; line: TopicLine };
export type RefusedLine = { where: string; reason: string };

/** The topics of an import, sorted by what the app does with each. */
export type TopicImport = {
  /** Topics on the chain that are not in Your Topics. They cost nothing. */
  free: { where: string; topic: Topic }[];
  /** Topics that are not on the chain. Each one costs a fee. */
  toCreate: ImportLine[];
  refused: RefusedLine[];
  /** The number of topics that are already in Your Topics. */
  listed: number;
};

/** Sorts lines. A topic in more than one line counts one time. */
export function sortImport(
  lines: ImportLine[],
  listed: (topic: string) => boolean,
  onChain: (topic: string) => Topic | undefined,
  refused: RefusedLine[] = [],
): TopicImport {
  const out: TopicImport = { free: [], toCreate: [], refused: [...refused], listed: 0 };
  const seen = new Set<string>();
  for (const { where, line } of lines) {
    if (seen.has(line.topic)) {
      continue;
    }
    seen.add(line.topic);
    const chain = onChain(line.topic);
    const error = lineError(line);
    if (listed(line.topic)) {
      out.listed++;
    } else if (chain) {
      out.free.push({ where, topic: chain });
    } else if (error) {
      out.refused.push({ where, reason: error });
    } else {
      out.toCreate.push({ where, line });
    }
  }
  return out;
}

/** Reads each line of text. A line that is not a topic line is refused. */
export function importFromText(
  text: string,
  listed: (topic: string) => boolean,
  onChain: (topic: string) => Topic | undefined,
): TopicImport {
  const lines: ImportLine[] = [];
  const refused: RefusedLine[] = [];
  text.split('\n').forEach((raw, i) => {
    if (raw.trim() === '') {
      return;
    }
    const line = parseTopicLine(raw);
    if (line) {
      lines.push({ where: `Line ${i + 1} (${line.topic})`, line });
    } else {
      refused.push({ where: `Line ${i + 1}`, reason: topicLineFormatError });
    }
  });
  return sortImport(lines, listed, onChain, refused);
}

const refusedLinesShown = 3;

/** The first refused lines, and the count of the others. */
export function refusedLineTexts(refused: RefusedLine[]): string[] {
  const more = refused.length - refusedLinesShown;
  const texts = refused.slice(0, refusedLinesShown).map((r) => `${r.where}: ${r.reason}`);
  if (more === 1) {
    texts.push('1 more line failed.');
  } else if (more > 1) {
    texts.push(`${more} more lines failed.`);
  }
  return texts;
}

export const defaultTopics: TopicLine[] = [
  { topic: 'a1a1a1a1', name: 'US Weekly', retentionDays: 7 },
  { topic: 'a2a2a2a2', name: 'Japan Weekly', retentionDays: 7 },
];
