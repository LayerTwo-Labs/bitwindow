import { act, cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { buildRoutes, type LayoutModule, matchRoute, type PageModule, routePath } from '@/lib/route-table';
import { createRouter, scrollPageIntoView } from '@/lib/router';

afterEach(() => {
  cleanup();
  window.history.replaceState(null, '', '/');
});

const page = (text: string, title?: string) => () =>
  Promise.resolve<PageModule>({ default: () => <p>{text}</p>, title });

const shellModule: LayoutModule = {
  default: ({ children }) => (
    <main>
      <nav>Shell</nav>
      {children}
    </main>
  ),
};

const shell = () => Promise.resolve(shellModule);

const routes = () =>
  buildRoutes(
    {
      '/src/app/(app)/page.tsx': page('Home'),
      '/src/app/(app)/send/page.tsx': page('Send', 'Send · BitWindow'),
      '/src/app/(app)/settings/conf/page.tsx': page('Conf'),
      '/src/app/login/page.tsx': page('Login', 'Sign in · BitWindow'),
    },
    { '/src/app/(app)/layout.tsx': shell },
  );

async function mount(path: string) {
  window.history.replaceState(null, '', path);
  const router = createRouter(routes());
  await router.ready();
  render(<router.Router />);
  return router;
}

const settle = () => act(() => new Promise((resolve) => setTimeout(resolve, 0)));

describe('routePath', () => {
  it('drops the file name and the folders in parentheses', () => {
    expect(routePath('/src/app/(app)/page.tsx')).toBe('/');
    expect(routePath('/src/app/(app)/send/page.tsx')).toBe('/send');
    expect(routePath('/src/app/(app)/sidechains/withdrawal-admin/page.tsx')).toBe('/sidechains/withdrawal-admin');
    expect(routePath('/src/app/login/page.tsx')).toBe('/login');
  });
});

describe('buildRoutes and matchRoute', () => {
  it('matches a path with or without a slash at the end, and gives null for an unknown path', () => {
    const table = routes();
    expect(matchRoute(table, '/send')?.path).toBe('/send');
    expect(matchRoute(table, '/send/')?.path).toBe('/send');
    expect(matchRoute(table, '/settings/conf')?.path).toBe('/settings/conf');
    expect(matchRoute(table, '/')?.path).toBe('/');
    expect(matchRoute(table, '/nope')).toBeNull();
    expect(matchRoute(table, '/send/more')).toBeNull();
  });

  it('gives each page the layouts of its folders', () => {
    const table = routes();
    expect(matchRoute(table, '/settings/conf')?.layouts).toEqual([shell]);
    expect(matchRoute(table, '/login')?.layouts).toEqual([]);
  });

  it('refuses two pages with one path', () => {
    expect(() =>
      buildRoutes({ '/src/app/(a)/x/page.tsx': page('A'), '/src/app/(b)/x/page.tsx': page('B') }, {}),
    ).toThrow('two pages have the path /x');
  });
});

describe('the router', () => {
  it('shows the page of the URL in its layout, with the page title', async () => {
    await mount('/send');
    expect(screen.getByText('Shell')).toBeTruthy();
    expect(screen.getByText('Send')).toBeTruthy();
    expect(document.title).toBe('Send · BitWindow');
  });

  it('shows the not-found page for an unknown path', async () => {
    await mount('/nope');
    expect(screen.getByRole('heading', { name: 'Page not found' })).toBeTruthy();
    expect(screen.queryByText('Shell')).toBeNull();
    expect(document.title).toBe('BitWindow');
  });

  it('pushes a page and keeps the layout', async () => {
    const router = await mount('/send');
    const nav = screen.getByText('Shell');
    const length = window.history.length;
    router.navigate('/?view=news');
    await settle();
    expect(window.location.pathname).toBe('/');
    expect(router.search()).toBe('?view=news');
    expect(window.history.length).toBe(length + 1);
    expect(screen.getByText('Home')).toBeTruthy();
    expect(screen.getByText('Shell')).toBe(nav);
    expect(document.title).toBe('BitWindow');
  });

  it('replaces the history entry with replace', async () => {
    const router = await mount('/send');
    const length = window.history.length;
    router.navigate('/settings/conf?file=a', { replace: true });
    await settle();
    expect(window.location.pathname + window.location.search).toBe('/settings/conf?file=a');
    expect(window.history.length).toBe(length);
    expect(screen.getByText('Conf')).toBeTruthy();
  });

  it('shows the page before at back', async () => {
    const router = await mount('/send');
    router.navigate('/login');
    await settle();
    expect(screen.getByText('Login')).toBeTruthy();
    router.back();
    await vi.waitFor(() => expect(window.location.pathname).toBe('/send'));
    await settle();
    expect(screen.getByText('Send')).toBeTruthy();
  });

  it('keeps the old page until the new page loads', async () => {
    let finish: (mod: PageModule) => void = () => undefined;
    const slow = () =>
      new Promise<PageModule>((resolve) => {
        finish = resolve;
      });
    window.history.replaceState(null, '', '/');
    const router = createRouter(buildRoutes({ '/src/app/page.tsx': page('Home'), '/src/app/slow/page.tsx': slow }, {}));
    await router.ready();
    render(<router.Router />);
    router.navigate('/slow');
    await settle();
    expect(window.location.pathname).toBe('/');
    expect(screen.getByText('Home')).toBeTruthy();
    finish({ default: () => <p>Slow</p> });
    await settle();
    expect(window.location.pathname).toBe('/slow');
    expect(screen.getByText('Slow')).toBeTruthy();
  });

  it('gives search params to the subscribers', async () => {
    const router = await mount('/settings');
    const seen: string[] = [];
    const stop = router.subscribe(() => seen.push(router.search()));
    router.navigate('/settings?section=about');
    router.navigate('?section=wallet');
    stop();
    expect(seen).toEqual(['?section=about', '?section=wallet']);
  });
});

Object.defineProperty(document.documentElement, 'clientHeight', { value: 844, configurable: true });

function pageAt(top: number) {
  const el = document.createElement('div');
  el.getBoundingClientRect = () => ({ top }) as DOMRect;
  el.getClientRects = () => [{ top }] as unknown as DOMRectList;
  el.scrollIntoView = vi.fn();
  return el;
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

describe('the scroll after a move', () => {
  const pageInMain = async (scroll?: boolean) => {
    const router = await mount('/send');
    const main = document.querySelector('main');
    const el = pageAt(-400);
    main?.prepend(el);
    router.navigate('/send?step=2', { scroll });
    await settle();
    return el;
  };

  it('scrolls the page in main into view', async () => {
    expect((await pageInMain()).scrollIntoView).toHaveBeenCalledOnce();
  });

  it('keeps the scroll with scroll false', async () => {
    expect((await pageInMain(false)).scrollIntoView).not.toHaveBeenCalled();
  });
});
