'use client';

import Image from 'next/image';
import { Fragment, type ReactNode, useCallback, useEffect, useRef, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { CaretLeftIcon, CaretRightIcon } from '@/components/icons';
import { Card, IconButton } from '@/components/ui';
import {
  type Article,
  type ArticleGroup,
  type Block,
  imageUrl,
  type Inline,
  type ListBlock,
  parseMarkdown,
  readTimeText,
  safeHref,
} from '@/lib/learn';
import { usePhone } from '@/lib/phone';

const cardGap = 12;

/** The article groups that BitWindow ships. */
export function Learn({ groups }: { groups: ArticleGroup[] }) {
  const phone = usePhone();
  const [open, setOpen] = useState<{ article: Article; group: string } | null>(null);
  return (
    <div className="flex flex-col gap-3">
      {groups.map((group) =>
        phone ? (
          <GroupList key={group.title} group={group} onOpen={(article) => setOpen({ article, group: group.title })} />
        ) : (
          <GroupCarousel key={group.title} group={group} onOpen={(article) => setOpen({ article, group: group.title })} />
        ),
      )}
      {open && <ArticleDialog article={open.article} groupTitle={open.group} onClose={() => setOpen(null)} />}
    </div>
  );
}

function GroupCarousel({ group, onOpen }: { group: ArticleGroup; onOpen: (article: Article) => void }) {
  const row = useRef<HTMLUListElement>(null);
  const [edges, setEdges] = useState({ scrolled: false, atEnd: true });
  const arrows = group.articles.length > 4;

  const update = useCallback(() => {
    const el = row.current;
    if (el) {
      setEdges({ scrolled: el.scrollLeft > 0, atEnd: el.scrollLeft + el.clientWidth >= el.scrollWidth - 1 });
    }
  }, []);

  useEffect(() => {
    update();
    window.addEventListener('resize', update);
    return () => window.removeEventListener('resize', update);
  }, [update]);

  const scroll = (direction: 1 | -1) => {
    const el = row.current;
    const card = el?.firstElementChild as HTMLElement | null;
    if (el && card) {
      el.scrollBy({ left: direction * (card.offsetWidth + cardGap) * 2, behavior: 'smooth' });
    }
  };

  return (
    <Card className="flex flex-col gap-3 p-4">
      <div className="flex items-center gap-2">
        <div className="flex min-w-0 flex-1 flex-col gap-0.5">
          <h2 className="text-[16px] font-semibold">{group.title}</h2>
          {group.subtitle && <p className="text-[13px] text-ink-2">{group.subtitle}</p>}
        </div>
        {arrows && edges.scrolled && (
          <IconButton label="Scroll left" onClick={() => scroll(-1)}>
            <CaretLeftIcon size={14} />
          </IconButton>
        )}
        {arrows && !edges.atEnd && (
          <IconButton label="Scroll right" onClick={() => scroll(1)}>
            <CaretRightIcon size={14} />
          </IconButton>
        )}
      </div>
      <ul
        ref={row}
        aria-label={group.title}
        onScroll={update}
        className="flex gap-3 overflow-x-auto [scrollbar-width:none]"
      >
        {group.articles.map((article) => (
          <li key={article.filename} className="flex w-[clamp(240px,calc((100%-36px)/4),420px)] shrink-0">
          <button
            type="button"
            onClick={() => onOpen(article)}
            className="flex h-[246px] w-full flex-col overflow-hidden rounded-card border border-line bg-canvas text-left hover:border-ink-2"
          >
            <div className="relative min-h-0 w-full flex-1">
<Image src={imageUrl(article.background)} alt="" fill sizes="420px" className="object-cover" />
</div>
            <div className="flex w-full items-center gap-2 px-3 py-2.5">
              <div className="flex min-w-0 flex-1 flex-col">
                <span className="truncate text-[13px] font-semibold">{article.title}</span>
                <span className="text-[12px] text-ink-2">{readTimeText(article.markdown)}</span>
              </div>
              <CaretRightIcon size={12} />
            </div>
          </button>
          </li>
        ))}
      </ul>
    </Card>
  );
}

function GroupList({ group, onOpen }: { group: ArticleGroup; onOpen: (article: Article) => void }) {
  return (
    <section className="flex flex-col gap-3">
      <div className="flex flex-col gap-0.5">
        <h2 className="text-[18px] font-semibold">{group.title}</h2>
        {group.subtitle && <p className="text-[13px] text-ink-2">{group.subtitle}</p>}
      </div>
      <Card className="flex flex-col px-4">
        <ul aria-label={group.title} className="flex flex-col divide-y divide-line">
          {group.articles.map((article) => (
            <li key={article.filename}>
              <button
                type="button"
                onClick={() => onOpen(article)}
                className="flex w-full items-center gap-3 py-2.5 text-left"
              >
                <Image src={imageUrl(article.background)} alt="" width={48} height={48} className="h-12 w-12 shrink-0 rounded-control object-cover" />
                <div className="flex min-w-0 flex-1 flex-col gap-0.5">
                  <span className="text-[15px]">{article.title}</span>
                  <span className="text-[12px] text-ink-2">{readTimeText(article.markdown)}</span>
                </div>
                <CaretRightIcon size={12} className="shrink-0 text-ink-2" />
              </button>
            </li>
          ))}
        </ul>
      </Card>
    </section>
  );
}

function ArticleDialog({ article, groupTitle, onClose }: { article: Article; groupTitle: string; onClose: () => void }) {
  const body = useRef<HTMLElement>(null);
  useEffect(() => body.current?.focus(), []);
  return (
    <Dialog title={groupTitle} className="w-[700px] max-h-[90vh]" onClose={onClose} onSubmit={onClose}>
      <article ref={body} tabIndex={-1} aria-label={article.title} className="flex flex-col outline-none select-text">
        {article.author && (
          <div className="mb-4 flex items-center gap-3">
            {article.authorImage && (
              <Image src={imageUrl(article.authorImage)} alt="" width={40} height={40} className="h-10 w-10 rounded-full object-cover object-top" />
            )}
            <span className="text-[13px] text-ink-2">{article.author}</span>
          </div>
        )}
        <h1 className="mb-5 text-[24px] leading-tight font-semibold">{article.title}</h1>
        <Markdown blocks={parseMarkdown(article.markdown)} />
      </article>
    </Dialog>
  );
}

function Markdown({ blocks }: { blocks: Block[] }) {
  return (
    <div className="flex flex-col gap-5 text-[15px] leading-normal break-words">
      {blocks.map((block, i) => (
        // biome-ignore lint/suspicious/noArrayIndexKey: the blocks of one article never move
        <MarkdownBlock key={i} block={block} />
      ))}
    </div>
  );
}

function MarkdownBlock({ block }: { block: Block }) {
  switch (block.kind) {
    case 'heading': {
      const size = block.level <= 2 ? 'text-[24px]' : block.level === 3 ? 'text-[20px]' : 'text-[17px]';
      return (
        <h2 className={`${size} mt-4 -mb-3 leading-tight font-semibold`}>
          <Inlines nodes={block.children} />
        </h2>
      );
    }
    case 'paragraph':
      return (
        <p>
          <Inlines nodes={block.children} />
        </p>
      );
    case 'quote':
      return (
        <blockquote className="border-l-2 border-line pl-3 text-ink-2">
          <Inlines nodes={block.children} />
        </blockquote>
      );
    case 'list':
      return <MarkdownList list={block} />;
    case 'code':
      return (
        <pre className="overflow-x-auto rounded-control bg-[#2b2b2b] p-4 font-mono text-[13px] text-white">{block.text}</pre>
      );
    case 'rule':
      return <hr className="border-line" />;
  }
}

function MarkdownList({ list }: { list: ListBlock }) {
  const items = list.items.map((item, i) => (
    // biome-ignore lint/suspicious/noArrayIndexKey: the items of one list never move
    <li key={i}>
      <Inlines nodes={item.children} />
      {item.sublists.map((sub, j) => (
        // biome-ignore lint/suspicious/noArrayIndexKey: the sublists of one item never move
        <div key={j} className="mt-2">
          <MarkdownList list={sub} />
        </div>
      ))}
    </li>
  ));
  return list.ordered ? (
    <ol start={list.start} className="flex list-decimal flex-col gap-2 pl-6">
      {items}
    </ol>
  ) : (
    <ul className="flex list-disc flex-col gap-2 pl-6">{items}</ul>
  );
}

function Inlines({ nodes }: { nodes: Inline[] }): ReactNode {
  return nodes.map((node, i) => (
    // biome-ignore lint/suspicious/noArrayIndexKey: the parts of one line never move
    <Fragment key={i}>{inline(node)}</Fragment>
  ));
}

function inline(node: Inline): ReactNode {
  switch (node.kind) {
    case 'text':
      return node.text;
    case 'strong':
      return (
        <strong className="font-semibold">
          <Inlines nodes={node.children} />
        </strong>
      );
    case 'em':
      return (
        <em>
          <Inlines nodes={node.children} />
        </em>
      );
    case 'code':
      return <code className="rounded-small bg-sunken px-1 font-mono text-[13px]">{node.text}</code>;
    case 'link':
      return safeHref(node.href) ? (
        <a href={node.href} target="_blank" rel="noopener noreferrer" className="text-accent underline">
          <Inlines nodes={node.children} />
        </a>
      ) : (
        <Inlines nodes={node.children} />
      );
  }
}
