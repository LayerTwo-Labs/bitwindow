import { useMemo, useSyncExternalStore } from 'react';
import { appRouter, type NavigateOptions } from '@/lib/router';

/** The path of the current URL, such as "/send". */
export function usePathname(): string {
  return useSyncExternalStore(appRouter.subscribe, appRouter.pathname);
}

/** The search params of the current URL. */
export function useSearchParams(): URLSearchParams {
  const search = useSyncExternalStore(appRouter.subscribe, appRouter.search);
  return useMemo(() => new URLSearchParams(search), [search]);
}

const router = {
  push: (href: string, options?: Omit<NavigateOptions, 'replace'>) => appRouter.navigate(href, options),
  replace: (href: string, options?: Omit<NavigateOptions, 'replace'>) =>
    appRouter.navigate(href, { ...options, replace: true }),
  back: appRouter.back,
  prefetch: appRouter.prefetch,
};

export type Router = typeof router;

/** Moves between the pages of the app. */
export function useRouter(): Router {
  return router;
}
