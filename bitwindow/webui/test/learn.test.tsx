import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { Learn } from '@/components/learn';
import type { Article, ArticleGroup } from '@/lib/learn';

let phone = false;
vi.mock('@/lib/phone', () => ({ usePhone: () => phone }));

afterEach(() => {
  cleanup();
  phone = false;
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
    expect(within(list).getAllByRole('button').length).toBe(5);
    expect(within(list).getAllByText('Read time: 1m').length).toBe(5);
  });

  it('opens an article with its author and markdown, and opens only web links', () => {
    render(<Learn groups={[group]} />);
    fireEvent.click(screen.getByRole('button', { name: /Article 1/ }));
    const dialog = screen.getByRole('dialog', { name: 'Getting Started' });
    expect(dialog.contains(document.activeElement)).toBe(true);
    expect(within(dialog).getByRole('heading', { name: 'Article 1' })).toBeTruthy();
    expect(within(dialog).getByText('Paul Sztorc')).toBeTruthy();
    expect(within(dialog).getByRole('heading', { name: 'Part 1' })).toBeTruthy();
    const link = within(dialog).getByRole('link', { name: 'the site' });
    expect(link.getAttribute('href')).toBe('https://drivechain.info');
    expect(link.getAttribute('rel')).toBe('noopener noreferrer');
    expect(within(dialog).queryByRole('link', { name: 'bad' })).toBeNull();
    fireEvent.keyDown(document.activeElement as Element, { key: 'Escape' });
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('shows a list of rows on a phone', () => {
    phone = true;
    render(<Learn groups={[group]} />);
    const list = screen.getByRole('list', { name: 'Getting Started' });
    expect(within(list).getAllByRole('listitem').length).toBe(5);
    fireEvent.click(within(list).getByRole('button', { name: /Article 3/ }));
    expect(screen.getByRole('dialog', { name: 'Getting Started' })).toBeTruthy();
  });
});
