import { type ReactNode, Suspense, use, useEffect, useLayoutEffect, useSyncExternalStore } from 'react';
import NotFound from '@/app/not-found';
import { buildRoutes, type LayoutModule, matchRoute, type PageModule, type Route, rootTitle } from '@/lib/route-table';

export type NavigateOptions = { replace?: boolean; scroll?: boolean };

type Loaded = { page: PageModule; layouts: LayoutModule[] };

type Place = { pathname: string; search: string };

const outsideWindow = (el: Element) => {
  const top = el.getBoundingClientRect().top;
  return top < 0 || top > document.documentElement.clientHeight;
};

/** Scrolls page into view when its top is out of the window. */
export function scrollPageIntoView(page: Element | null | undefined) {
  if (!page || page.getClientRects().length === 0 || !outsideWindow(page)) {
    return;
  }
  document.documentElement.scrollTop = 0;
  if (outsideWindow(page)) {
    page.scrollIntoView();
  }
}

/** A router on the History API for routes. Pages load before the URL changes, so the old page shows until then. */
export function createRouter(routes: Map<string, Route>) {
  const loading = new Map<Route, Promise<Loaded>>();
  const loaded = new Map<Route, Loaded>();
  const listeners = new Set<() => void>();
  let place: Place = { pathname: '', search: '' };
  let pending = 0;
  let scrollAfterCommit = false;

  const load = (route: Route): Promise<Loaded> => {
    let promise = loading.get(route);
    if (!promise) {
      promise = Promise.all([route.page(), Promise.all(route.layouts.map((l) => l()))]).then(
        ([page, layouts]) => {
          const done = { page, layouts };
          loaded.set(route, done);
          return done;
        },
        (err: unknown) => {
          loading.delete(route);
          throw err;
        },
      );
      loading.set(route, promise);
    }
    return promise;
  };

  const current = (): Place => {
    const { pathname, search } = window.location;
    if (pathname !== place.pathname || search !== place.search) {
      place = { pathname, search };
    }
    return place;
  };

  const notify = () => {
    for (const listener of listeners) {
      listener();
    }
  };

  /** Runs commit when the route of url has loaded. fail runs instead when the load fails. */
  const whenLoaded = (url: URL, commit: () => void, fail: () => void) => {
    const route = matchRoute(routes, url.pathname);
    const seq = ++pending;
    if (!route || loaded.has(route)) {
      commit();
      return;
    }
    load(route).then(
      () => {
        if (seq === pending) {
          commit();
        }
      },
      () => {
        if (seq === pending) {
          fail();
        }
      },
    );
  };

  const onPopState = () => whenLoaded(new URL(window.location.href), notify, () => window.location.reload());

  const subscribe = (listener: () => void) => {
    if (listeners.size === 0) {
      window.addEventListener('popstate', onPopState);
    }
    listeners.add(listener);
    return () => {
      listeners.delete(listener);
      if (listeners.size === 0) {
        window.removeEventListener('popstate', onPopState);
      }
    };
  };

  /** Shows href. A URL of another origin, or a page that fails to load, gets a full page load. */
  const navigate = (href: string, options: NavigateOptions = {}) => {
    const to = new URL(href, window.location.href);
    if (to.origin !== window.location.origin) {
      window.location.assign(to.href);
      return;
    }
    whenLoaded(
      to,
      () => {
        scrollAfterCommit = options.scroll !== false && to.href !== window.location.href;
        if (options.replace) {
          window.history.replaceState(null, '', to.href);
        } else {
          window.history.pushState(null, '', to.href);
        }
        notify();
      },
      () => window.location.assign(to.href),
    );
  };

  /** Loads the page of href ahead. A production build only, as the page files of a dev server change. */
  const prefetch = (href: string) => {
    if (!import.meta.env.PROD) {
      return;
    }
    const route = matchRoute(routes, new URL(href, window.location.href).pathname);
    if (route && !loaded.has(route)) {
      // A failed load leaves the route unloaded: navigate loads it again and handles the error.
      load(route).catch(() => undefined);
    }
  };

  /** Loads the page of the current URL. */
  const ready = (): Promise<void> => {
    const route = matchRoute(routes, window.location.pathname);
    return route ? load(route).then(() => undefined) : Promise.resolve();
  };

  function RoutePage({ route }: { route: Route }) {
    const { page, layouts } = loaded.get(route) ?? use(load(route));
    const title = page.title ?? rootTitle;
    useEffect(() => {
      document.title = title;
    }, [title]);
    const Page = page.default;
    let tree: ReactNode = <Page />;
    for (const { default: Layout } of [...layouts].reverse()) {
      tree = <Layout>{tree}</Layout>;
    }
    return tree;
  }

  function MissingPage() {
    useEffect(() => {
      document.title = rootTitle;
    }, []);
    return <NotFound />;
  }

  /** The page of the current URL in its layouts, or the not-found page. */
  function Router() {
    const { pathname } = useSyncExternalStore(subscribe, current);
    useLayoutEffect(() => {
      if (scrollAfterCommit) {
        scrollAfterCommit = false;
        scrollPageIntoView(document.querySelector('main')?.firstElementChild);
      }
    });
    const route = matchRoute(routes, pathname);
    return <Suspense fallback={null}>{route ? <RoutePage route={route} /> : <MissingPage />}</Suspense>;
  }

  return {
    Router,
    navigate,
    prefetch,
    ready,
    back: () => window.history.back(),
    subscribe,
    pathname: () => current().pathname,
    search: () => current().search,
  };
}

export type AppRouter = ReturnType<typeof createRouter>;

export const appRouter: AppRouter = createRouter(
  buildRoutes(
    import.meta.glob<PageModule>('/src/app/**/page.tsx'),
    import.meta.glob<LayoutModule>('/src/app/**/layout.tsx'),
  ),
);
