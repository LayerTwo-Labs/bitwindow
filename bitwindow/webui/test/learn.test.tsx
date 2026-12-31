import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { Learn } from '@/components/learn';
import type { Article, ArticleGroup } from '@/lib/learn';
import { RpcProvider } from '@/lib/rpc';

const push = vi.fn();
const back = vi.fn();
let search = '';
vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ back, push, replace: vi.fn() }),
  usePathname: () => '/learn',
  useSearchParams: () => new URLSearchParams(search),
}));

afterEach(() => {
  cleanup();
  push.mockReset();
  back.mockReset();
  search = '';
});

function article(n: number, extra: Partial<Article> = {}): Article {
  return {
    title: `Article ${n}`,
    markdown: `## Part ${n}\n\nSee [the site](https://drivechain.info) and [bad](javascript:alert(1)).`,
    filename: `beginner/${n}.mdx`,
    background: null,
    author: null,
    authorImage: null,
    ...extra,
  };
}

const group: ArticleGroup = {
  title: 'Getting Started',
  subtitle: 'Start your Drivechain journey with the basics',
  articles: [article(1, { author: 'Paul Sztorc', authorImage: 'paul-sztorc.png', background: 'orbits.png' }), ...[2, 3, 4, 5].map((n) => article(n))],
};

describe('learn page', () => {
  it('shows each group with its articles and read times', () => {
    render(<Learn groups={[group]} />);
    expect(screen.getByRole('heading', { name: 'Getting Started' })).toBeTruthy();
    expect(screen.getByText('Start your Drivechain journey with the basics')).toBeTruthy();
    const list = screen.getByRole('list', { name: 'Getting Started' });
    expect(within(list).getAllByRole('listitem').length).toBe(5);
    expect(within(list).getAllByText('Read time: 1m').length).toBe(5);
  });

  it('opens an article with its author and markdown, and opens only web links', () => {
    render(<Learn groups={[group]} />);
    fireEvent.click(screen.getByRole('button', { name: /Article 1/ }));
    const panel = screen.getByRole('region', { name: 'Getting Started' });
    expect(within(panel).getByRole('heading', { name: 'Article 1' })).toBeTruthy();
    expect(within(panel).getByText('Paul Sztorc')).toBeTruthy();
    expect(within(panel).getByRole('heading', { name: 'Part 1' })).toBeTruthy();
    const link = within(panel).getByRole('link', { name: 'the site' });
    expect(link.getAttribute('href')).toBe('https://drivechain.info');
    expect(link.getAttribute('rel')).toBe('noopener noreferrer');
    expect(within(panel).queryByRole('link', { name: 'bad' })).toBeNull();
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(screen.queryByRole('region', { name: 'Getting Started' })).toBeNull();
  });

  it('lists the tools and opens them', () => {
    render(
      <RpcProvider transport={createRouterTransport(() => {})}>
        <Learn groups={[group]} />
      </RpcProvider>,
    );
    expect(screen.getByRole('heading', { name: 'Tools' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Decode Transaction' })).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Hash Calculator' }));
    expect(push).toHaveBeenCalledWith('/hash-calculator');
    fireEvent.click(screen.getByRole('button', { name: 'Merkle Tree' }));
    expect(push).toHaveBeenCalledWith('/learn?tool=merkle-tree');
  });

  it('shows the Merkle Tree for its URL, and goes back from it', () => {
    search = 'tool=merkle-tree';
    render(
      <RpcProvider transport={createRouterTransport(() => {})}>
        <Learn groups={[group]} />
      </RpcProvider>,
    );
    expect(screen.getByRole('heading', { name: 'Merkle Tree' })).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Back' }));
    expect(back).toHaveBeenCalled();
  });
});
