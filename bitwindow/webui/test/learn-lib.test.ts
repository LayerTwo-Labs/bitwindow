import { existsSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { groupName, imageUrl, parseArticle, parseInline, parseMarkdown, readTimeMinutes, readTimeText, safeHref } from '@/lib/learn';
import { articleImageFiles, readArticleImage } from '@/lib/learn-files';
import { articleGroups } from '@/lib/learn-groups';

describe('learn articles', () => {
  it('reads the front matter, and unquotes its values', () => {
    const article = parseArticle(
      "---\ntitle: 'What is it?'\nbackground: \"orbits.png\"\nauthor: Paul Sztorc\n---\n\n# Body\n",
      'beginner/a.mdx',
    );
    expect(article).toEqual({
      title: 'What is it?',
      markdown: '# Body',
      filename: 'beginner/a.mdx',
      background: 'orbits.png',
      author: 'Paul Sztorc',
      authorImage: null,
    });
    expect(parseArticle('no front matter', 'x.mdx')).toBeNull();
  });

  it('names the groups like BitWindow', () => {
    expect(groupName('beginner')).toEqual({ title: 'Getting Started', subtitle: 'Start your Drivechain journey with the basics' });
    expect(groupName('extras')).toEqual({ title: 'Extras', subtitle: '' });
  });

  it('counts 200 words a minute, at least one minute', () => {
    expect(readTimeMinutes('')).toBe(1);
    expect(readTimeMinutes('word '.repeat(201))).toBe(2);
    expect(readTimeText('word '.repeat(200 * 65))).toBe('Read time: 1h05m');
    expect(readTimeText('short')).toBe('Read time: 1m');
  });

  it('gives an article with no background the default picture', () => {
    expect(imageUrl(null)).toBe('/learn-images/article-beginner.png');
    expect(imageUrl('orbits.png')).toBe('/learn-images/orbits.png');
  });

  it('opens only http and https links', () => {
    expect(safeHref('https://drivechain.info')).toBe(true);
    expect(safeHref('javascript:alert(1)')).toBe(false);
  });
});

describe('learn markdown', () => {
  it('reads bold, italic, code and links in a line', () => {
    expect(parseInline('a **b** *c* `d` [e](https://x.io) f')).toEqual([
      { kind: 'text', text: 'a ' },
      { kind: 'strong', children: [{ kind: 'text', text: 'b' }] },
      { kind: 'text', text: ' ' },
      { kind: 'em', children: [{ kind: 'text', text: 'c' }] },
      { kind: 'text', text: ' ' },
      { kind: 'code', text: 'd' },
      { kind: 'text', text: ' ' },
      { kind: 'link', href: 'https://x.io', children: [{ kind: 'text', text: 'e' }] },
      { kind: 'text', text: ' f' },
    ]);
    expect(parseInline('2 * 3 * 4')).toEqual([{ kind: 'text', text: '2 * 3 * 4' }]);
  });

  it('splits headings, paragraphs, lists, code, quotes and rules', () => {
    const blocks = parseMarkdown(
      [
        '## Title',
        'one',
        'two',
        '',
        '- a',
        '- b',
        '  more',
        '',
        '3. c',
        '4. d',
        '',
        '```',
        '# not a heading',
        '----',
        '```',
        '> quoted',
        '',
        '---',
      ].join('\n'),
    );
    expect(blocks.map((b) => b.kind)).toEqual(['heading', 'paragraph', 'list', 'list', 'code', 'quote', 'rule']);
    expect(blocks[1]).toEqual({ kind: 'paragraph', children: [{ kind: 'text', text: 'one two' }] });
    expect(blocks[2]).toMatchObject({
      ordered: false,
      items: [{ children: [{ text: 'a' }] }, { children: [{ text: 'b more' }] }],
    });
    expect(blocks[3]).toMatchObject({ ordered: true, start: 3 });
    expect(blocks[4]).toEqual({ kind: 'code', text: '# not a heading\n----' });
  });

  it('keeps a deeper list inside the item above it', () => {
    const [list, after] = parseMarkdown(
      ['2. two', '   - note', '3. three', '   1. a', '   2. b', '', '4. four'].join('\n'),
    );
    expect(list).toMatchObject({
      ordered: true,
      start: 2,
      items: [
        { children: [{ text: 'two' }], sublists: [{ ordered: false, items: [{ children: [{ text: 'note' }] }] }] },
        { children: [{ text: 'three' }], sublists: [{ ordered: true, start: 1, items: [{}, {}] }] },
      ],
    });
    expect(list.kind === 'list' && list.items.length).toBe(2);
    expect(after).toMatchObject({ kind: 'list', start: 4 });
  });
});

describe('learn files', () => {
  it('reads every article BitWindow ships, with pictures that exist', () => {
    const groups = articleGroups;
    expect(groups.map((g) => g.title)).toEqual(['Getting Started']);
    const articles = groups[0].articles;
    expect(articles.length).toBe(10);
    expect(articles.map((a) => a.title)).toContain('What is Drivechain?');
    const files = articleImageFiles();
    for (const article of articles) {
      expect(article.title).not.toBe('Untitled');
      for (const image of [article.background, article.authorImage]) {
        if (image !== null) {
          expect(files).toContain(image);
        }
      }
    }
    for (const file of files) {
      expect(readArticleImage(file).subarray(1, 4).toString()).toBe('PNG');
    }
  });

  it('reads no file outside the picture folder', () => {
    expect(() => readArticleImage('../beginner/usage-tour.mdx')).toThrow();
    expect(existsSync(path.join(process.cwd(), '..', 'assets', 'articles', 'images'))).toBe(true);
  });
});

describe('the shipped quiz', () => {
  it('keeps the sub questions of question 3 inside it', () => {
    const quiz = articleGroups[0].articles.find((a) => a.filename.endsWith('drivechain-quiz.mdx'));
    const lists = parseMarkdown(quiz?.markdown ?? '').filter((b) => b.kind === 'list');
    expect(lists[0]).toMatchObject({ start: 0 });
    expect(lists[0].kind === 'list' && lists[0].items.length).toBe(4);
    expect(lists[0].kind === 'list' && lists[0].items[3].sublists[0].items.length).toBe(3);
    expect(lists[1]).toMatchObject({ start: 4 });
  });
});
