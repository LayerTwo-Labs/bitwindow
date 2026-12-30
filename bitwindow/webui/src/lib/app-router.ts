'use client';

import { useRouter } from 'next/navigation';
import { useLayoutEffect, useMemo } from 'react';

type AppRouter = ReturnType<typeof useRouter>;
type NavigateOptions = Parameters<AppRouter['push']>[1];

/** True when href is the page at current with other search params or hash. The page then needs no fetch. */
export function samePage(current: string, href: string): boolean {
  const from = new URL(current);
  const to = new URL(href, from);
  return to.origin === from.origin && to.pathname === from.pathname;
}

/** The search string of a same-page push or replace that still has to scroll, or null. */
let scrollTo: string | null = null;

const outsideWindow = (el: Element) => {
  const top = el.getBoundingClientRect().top;
  return top < 0 || top > document.documentElement.clientHeight;
};

/** Scrolls page into view when its top is out of the window, as a Next navigation does. */
export function scrollPageIntoView(page: Element | null | undefined) {
  if (!page || page.getClientRects().length === 0 || !outsideWindow(page)) {
    return;
  }
  document.documentElement.scrollTop = 0;
  if (outsideWindow(page)) {
    page.scrollIntoView();
  }
}

/** Scrolls the page in main into view after a same-page push or replace commits. search is the current search string. */
export function useSamePageScroll(search: string) {
  useLayoutEffect(() => {
    if (scrollTo === search) {
      scrollTo = null;
      scrollPageIntoView(document.querySelector('main')?.firstElementChild);
    }
  }, [search]);
}

function changeUrl(href: string, options: NavigateOptions, replace: boolean) {
  const to = new URL(href, window.location.href);
  scrollTo = options?.scroll !== false && to.href !== window.location.href ? to.searchParams.toString() : null;
  if (replace) {
    window.history.replaceState(null, '', href);
  } else {
    window.history.pushState(null, '', href);
  }
}

/** The Next router, but push and replace to the same page change the URL through the History API with no page fetch. */
export function useAppRouter(): AppRouter {
  const router = useRouter();
  return useMemo(
    () => ({
      ...router,
      push: (...args: Parameters<AppRouter['push']>) => {
        if (samePage(window.location.href, args[0])) {
          changeUrl(args[0], args[1], false);
        } else {
          router.push(...args);
        }
      },
      replace: (...args: Parameters<AppRouter['replace']>) => {
        if (samePage(window.location.href, args[0])) {
          changeUrl(args[0], args[1], true);
        } else {
          router.replace(...args);
        }
      },
    }),
    [router],
  );
}
