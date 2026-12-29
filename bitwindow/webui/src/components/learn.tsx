'use client';

import Image from 'next/image';
import { useSearchParams } from 'next/navigation';
import { Fragment, type ReactNode, useState } from 'react';
import { MerkleTree } from '@/components/merkle-tree';
import type { ModernIconName } from '@/components/modern/icon';
import { ListCard, Panel, ToolPage } from '@/components/modern/page';
import { Card, Row } from '@/components/modern/parts';
import { TransactionDialog } from '@/components/transaction-dialog';
import { useAppRouter } from '@/lib/app-router';
import {
  type Article,
  type ArticleGroup,
  type Block,
  type Inline,
  imageUrl,
  type ListBlock,
  merkleTreePath,
  parseMarkdown,
  readTimeText,
  safeHref,
} from '@/lib/learn';
import { pageInMode, publicMode } from '@/lib/mode';

/** A crypto tool of the Learn page, with the route it opens. */
const tools: { label: string; icon: ModernIconName; href: string }[] = [
  { label: 'Hash Calculator', icon: 'badgeCheck', href: '/hash-calculator' },
  { label: 'Converter', icon: 'arrowRightLeft', href: '/converter' },
  { label: 'HD Wallet Explorer', icon: 'wallet', href: '/hd-wallet' },
];

/** The article groups that BitWindow ships, then the crypto tools. */
export function Learn({ groups }: { groups: ArticleGroup[] }) {
  const router = useAppRouter();
  const [open, setOpen] = useState<{ article: Article; group: string } | null>(null);
  const tool = useSearchParams().get('tool');
  const [decode, setDecode] = useState(false);
  if (tool === 'merkle-tree') {
    return <MerkleTree txids={[]} onBack={() => router.back()} />;
  }
  const row = ({ label, icon, href }: (typeof tools)[number]) =>
    pageInMode(href) && <Row key={label} icon={icon} title={label} onClick={() => router.push(href)} />;
  return (
    <ToolPage
      title="Learn"
      phonePage
      panel={
        open && (
          <Panel title={open.group} onClose={() => setOpen(null)}>
            <ArticleBody article={open.article} />
          </Panel>
        )
      }
    >
      {groups
        .filter((group) => group.articles.length > 0)
        .map((group) => (
          <ListCard
            key={group.title}
            title={group.title}
            top={group.subtitle && <p className="line-clamp-2 pb-2 text-[14px] leading-[1.25] text-ink-2">{group.subtitle}</p>}
            empty=""
          >
            {group.articles.map((article) => (
              <Row
                key={article.filename}
                leading={
                  <Image
                    src={imageUrl(article.background)}
                    alt=""
                    width={44}
                    height={44}
                    className="size-11 shrink-0 rounded-[12px] object-cover"
                  />
                }
                title={article.title}
                subtitle={readTimeText(article.markdown)}
                onClick={() => setOpen(open?.article === article ? null : { article, group: group.title })}
              />
            ))}
          </ListCard>
        ))}
      <Card title="Tools">
        {row(tools[0])}
        <Row icon="layers" title="Merkle Tree" onClick={() => router.push(merkleTreePath)} />
        {row(tools[1])}
        {row(tools[2])}
        {!publicMode && <Row icon="iconInfo" title="Decode Transaction" onClick={() => setDecode(true)} />}
      </Card>
      {decode && <TransactionDialog onClose={() => setDecode(false)} />}
    </ToolPage>
  );
}

/** The author, the title and the text of an article. */
function ArticleBody({ article }: { article: Article }) {
  return (
    <article aria-label={article.title} className="flex flex-col select-text">
      {article.author && (
        <div className="mb-4 flex items-center gap-3">
          {article.authorImage && (
            <Image src={imageUrl(article.authorImage)} alt="" width={40} height={40} className="h-10 w-10 rounded-full object-cover object-top" />
          )}
          <span className="text-[13px] text-ink-2">{article.author}</span>
        </div>
      )}
      <h1 className="mb-5 text-[24px] leading-tight font-medium">{article.title}</h1>
      <Markdown blocks={parseMarkdown(article.markdown)} />
    </article>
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
