import { cleanup, render } from '@testing-library/react';
import { createElement } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { samePage, scrollPageIntoView, useAppRouter, useSamePageScroll } from '@/lib/app-router';

const push = vi.fn();
vi.mock('next/navigation', () => ({ useRouter: () => ({ push, replace: vi.fn(), back: vi.fn(), prefetch: vi.fn() }) }));

afterEach(() => {
  cleanup();
  push.mockReset();
  window.history.replaceState(null, '', '/');
});

describe('samePage', () => {
  const at = 'https://wallet.example/settings?section=wallet';

  it('is true for other search params or a hash on the same page', () => {
    expect(samePage(at, '/settings?section=about')).toBe(true);
    expect(samePage(at, '/settings')).toBe(true);
    expect(samePage(at, '?section=network')).toBe(true);
    expect(samePage(at, '#top')).toBe(true);
    expect(samePage('https://wallet.example/', '/?view=news')).toBe(true);
  });

  it('is false for another page or origin', () => {
    expect(samePage(at, '/send')).toBe(false);
    expect(samePage(at, '/settings/conf?file=x')).toBe(false);
    expect(samePage(at, 'https://other.example/settings')).toBe(false);
    expect(samePage('https://wallet.example/chain?name=thunder', '/sidechains')).toBe(false);
  });
});

Object.defineProperty(document.documentElement, 'clientHeight', { value: 844, configurable: true });

function pageAt(top: number) {
  const page = document.createElement('div');
  page.getBoundingClientRect = () => ({ top }) as DOMRect;
  page.getClientRects = () => [{ top }] as unknown as DOMRectList;
  page.scrollIntoView = vi.fn();
  return page;
}

describe('scrollPageIntoView', () => {
  it('scrolls a page with its top out of the window, and leaves a page with its top in the window', () => {
    const above = pageAt(-400);
    scrollPageIntoView(above);
    expect(above.scrollIntoView).toHaveBeenCalledOnce();
    const shown = pageAt(60);
    scrollPageIntoView(shown);
    expect(shown.scrollIntoView).not.toHaveBeenCalled();
  });
});

function Page({ search, href, scroll }: { search: string; href: string; scroll?: boolean }) {
  const router = useAppRouter();
  useSamePageScroll(search);
  return createElement('button', { type: 'button', onClick: () => router.push(href, scroll === false ? { scroll } : undefined) });
}

describe('useAppRouter', () => {
  const setup = (scroll?: boolean) => {
    const main = document.createElement('main');
    const page = pageAt(-400);
    main.append(page);
    document.body.append(main);
    const view = render(createElement(Page, { search: '', href: '/?view=news', scroll }));
    view.container.querySelector('button')?.click();
    view.rerender(createElement(Page, { search: 'view=news', href: '/?view=news', scroll }));
    main.remove();
    return page;
  };

  it('changes the search params of the same page with no page fetch and scrolls the page as Next does', () => {
    const page = setup();
    expect(window.location.search).toBe('?view=news');
    expect(push).not.toHaveBeenCalled();
    expect(page.scrollIntoView).toHaveBeenCalledOnce();
  });

  it('keeps the scroll with scroll false', () => {
    expect(setup(false).scrollIntoView).not.toHaveBeenCalled();
  });

  it('opens another page through the Next router', () => {
    const view = render(createElement(Page, { search: '', href: '/send' }));
    view.container.querySelector('button')?.click();
    expect(push).toHaveBeenCalledWith('/send', undefined);
  });
});
