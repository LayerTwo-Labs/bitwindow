import { compactDuration } from '@/lib/network';

export const learnPath = '/learn';

/** The Merkle Tree tool of the Learn page. */
export const merkleTreePath = `${learnPath}?tool=merkle-tree`;

/** The URL path of the article pictures. */
export const learnImagesPath = '/learn-images';

/** The picture of an article with no background of its own. */
export const defaultBackground = 'article-beginner.png';

export type Article = {
  title: string;
  markdown: string;
  filename: string;
  background: string | null;
  author: string | null;
  authorImage: string | null;
};

export type ArticleGroup = { title: string; subtitle: string; articles: Article[] };

function unquote(value: string | undefined): string | null {
  if (value === undefined) {
    return null;
  }
  const trimmed = value.trim();
  if (trimmed.length >= 2 && (trimmed[0] === '"' || trimmed[0] === "'") && trimmed.endsWith(trimmed[0])) {
    return trimmed.slice(1, -1);
  }
  return trimmed;
}

/** Reads the front matter and the markdown of an article file. Null when the file has no front matter. */
export function parseArticle(content: string, filename: string): Article | null {
  const match = /^---\s*\n([\s\S]*?)\n---\s*\n([\s\S]*)$/.exec(content);
  if (!match) {
    return null;
  }
  const [, front, markdown] = match;
  const field = (name: string) => unquote(new RegExp(`^${name}:(.+)$`, 'm').exec(front)?.[1]);
  return {
    title: field('title') ?? 'Untitled',
    markdown: markdown.trim(),
    filename,
    background: field('background'),
    author: field('author'),
    authorImage: field('authorImage'),
  };
}

const groupNames: Record<string, { title: string; subtitle: string }> = {
  beginner: { title: 'Getting Started', subtitle: 'Start your Drivechain journey with the basics' },
  intermediate: { title: 'Intermediate Concepts', subtitle: 'Dive deeper into core concepts' },
  advanced: { title: 'Advanced Topics', subtitle: 'Master advanced techniques' },
};

/** The title and subtitle of the group in one article folder. */
export function groupName(folder: string): { title: string; subtitle: string } {
  return groupNames[folder] ?? { title: folder.charAt(0).toUpperCase() + folder.slice(1), subtitle: '' };
}

/** Minutes to read a text at 200 words a minute, at least 1. */
export function readTimeMinutes(text: string): number {
  const words = text.match(/\S+/g)?.length ?? 0;
  return Math.max(Math.ceil(words / 200), 1);
}

export function readTimeText(markdown: string): string {
  return `Read time: ${compactDuration(readTimeMinutes(markdown) * 60)}`;
}

export function imageUrl(file: string | null): string {
  return `${learnImagesPath}/${file ?? defaultBackground}`;
}

export type Inline =
  | { kind: 'text'; text: string }
  | { kind: 'strong'; children: Inline[] }
  | { kind: 'em'; children: Inline[] }
  | { kind: 'code'; text: string }
  | { kind: 'link'; href: string; children: Inline[] };

export type ListItem = { children: Inline[]; sublists: ListBlock[] };

export type ListBlock = { kind: 'list'; ordered: boolean; start: number; items: ListItem[] };

export type Block =
  | { kind: 'heading'; level: number; children: Inline[] }
  | { kind: 'paragraph'; children: Inline[] }
  | ListBlock
  | { kind: 'code'; text: string }
  | { kind: 'quote'; children: Inline[] }
  | { kind: 'rule' };

const inlinePattern = /\*\*(.+?)\*\*|\*([^*\s](?:[^*]*[^*\s])?)\*|`([^`]+)`|\[([^\]]+)\]\(([^)\s]+)\)/;

/** Splits a line of markdown into text, bold, italic, code and links. */
export function parseInline(text: string): Inline[] {
  const out: Inline[] = [];
  let rest = text;
  while (rest !== '') {
    const m = inlinePattern.exec(rest);
    if (!m) {
      out.push({ kind: 'text', text: rest });
      break;
    }
    if (m.index > 0) {
      out.push({ kind: 'text', text: rest.slice(0, m.index) });
    }
    if (m[1] !== undefined) {
      out.push({ kind: 'strong', children: parseInline(m[1]) });
    } else if (m[2] !== undefined) {
      out.push({ kind: 'em', children: parseInline(m[2]) });
    } else if (m[3] !== undefined) {
      out.push({ kind: 'code', text: m[3] });
    } else {
      out.push({ kind: 'link', href: m[5], children: parseInline(m[4]) });
    }
    rest = rest.slice(m.index + m[0].length);
  }
  return out;
}

const bulletItem = /^\s*[-*+]\s+(.*)$/;
const numberItem = /^\s*(\d+)\.\s+(.*)$/;
const listMarker = /^(\s*)(?:([-*+])|(\d+)\.)\s+(.*)$/;

type Marker = { indent: number; ordered: boolean; number: number; text: string };

function marker(line: string): Marker | null {
  const m = listMarker.exec(line);
  if (!m) {
    return null;
  }
  return { indent: m[1].length, ordered: m[3] !== undefined, number: Number(m[3] ?? 1), text: m[4] };
}

/** Reads one list from line i. A deeper marker starts a sublist of the item above it. */
function parseList(lines: string[], start: number): [ListBlock, number] {
  const first = marker(lines[start]) as Marker;
  const items: { text: string; sublists: ListBlock[] }[] = [];
  let i = start;
  while (i < lines.length && lines[i].trim() !== '') {
    const m = marker(lines[i]);
    if (m && m.indent === first.indent && m.ordered === first.ordered) {
      items.push({ text: m.text, sublists: [] });
      i++;
    } else if (m && m.indent > first.indent && items.length > 0) {
      const [sub, next] = parseList(lines, i);
      items[items.length - 1].sublists.push(sub);
      i = next;
    } else if (m) {
      break;
    } else {
      items[items.length - 1].text += ` ${lines[i].trim()}`;
      i++;
    }
  }
  const list: ListBlock = {
    kind: 'list',
    ordered: first.ordered,
    start: first.number,
    items: items.map((item) => ({ children: parseInline(item.text.trim()), sublists: item.sublists })),
  };
  return [list, i];
}

/** Splits article markdown into blocks: headings, paragraphs, lists, code, quotes and rules. */
export function parseMarkdown(markdown: string): Block[] {
  const lines = markdown.replace(/\r\n/g, '\n').split('\n');
  const blocks: Block[] = [];
  let i = 0;
  while (i < lines.length) {
    const line = lines[i];
    if (line.trim() === '') {
      i++;
      continue;
    }
    if (line.trimStart().startsWith('```')) {
      const code: string[] = [];
      i++;
      while (i < lines.length && !lines[i].trimStart().startsWith('```')) {
        code.push(lines[i]);
        i++;
      }
      i++;
      blocks.push({ kind: 'code', text: code.join('\n') });
      continue;
    }
    const heading = /^(#{1,6})\s+(.*)$/.exec(line);
    if (heading) {
      blocks.push({ kind: 'heading', level: heading[1].length, children: parseInline(heading[2].trim()) });
      i++;
      continue;
    }
    if (/^\s*([-*_])(\s*\1){2,}\s*$/.test(line)) {
      blocks.push({ kind: 'rule' });
      i++;
      continue;
    }
    if (line.startsWith('>')) {
      const quote: string[] = [];
      while (i < lines.length && lines[i].startsWith('>')) {
        quote.push(lines[i].replace(/^>\s?/, ''));
        i++;
      }
      blocks.push({ kind: 'quote', children: parseInline(quote.join(' ').trim()) });
      continue;
    }
    if (marker(line)) {
      const [list, next] = parseList(lines, i);
      blocks.push(list);
      i = next;
      continue;
    }
    const paragraph: string[] = [];
    while (
      i < lines.length &&
      lines[i].trim() !== '' &&
      !/^#{1,6}\s/.test(lines[i]) &&
      !lines[i].trimStart().startsWith('```') &&
      !bulletItem.test(lines[i]) &&
      !numberItem.test(lines[i])
    ) {
      paragraph.push(lines[i].trim());
      i++;
    }
    blocks.push({ kind: 'paragraph', children: parseInline(paragraph.join(' ')) });
  }
  return blocks;
}

/** True for a link the page opens in a new tab. Other schemes stay plain text. */
export function safeHref(href: string): boolean {
  return /^https?:\/\//i.test(href);
}
