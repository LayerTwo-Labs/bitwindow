import type { ComponentType, ReactNode } from 'react';

/** A page.tsx module. title is the document title of the page. */
export type PageModule = { default: ComponentType; title?: string };

/** A layout.tsx module. It wraps the pages in its folder and below. */
export type LayoutModule = { default: ComponentType<{ children: ReactNode }> };

export type Load<T> = () => Promise<T>;

/** The page at a URL path, and its layouts from the outer one to the inner one. */
export type Route = { path: string; page: Load<PageModule>; layouts: Load<LayoutModule>[] };

/** The document title of a page with no title. */
export const rootTitle = 'BitWindow';

const appDir = '/src/app';
const group = /^\(.+\)$/;

/** The URL path of a page file such as "/src/app/(app)/send/page.tsx", which is "/send". A folder in parentheses adds no segment. */
export function routePath(file: string): string {
  const folders = file
    .slice(appDir.length + 1)
    .split('/')
    .slice(0, -1);
  return `/${folders.filter((f) => !group.test(f)).join('/')}`;
}

/** The routes of the page and layout files, by URL path. Keys are paths such as "/src/app/(app)/send/page.tsx". */
export function buildRoutes(
  pages: Record<string, Load<PageModule>>,
  layouts: Record<string, Load<LayoutModule>>,
): Map<string, Route> {
  const routes = new Map<string, Route>();
  for (const [file, page] of Object.entries(pages)) {
    const path = routePath(file);
    const other = routes.get(path);
    if (other) {
      throw new Error(`two pages have the path ${path}`);
    }
    const folders = file.split('/').slice(0, -1);
    const wrappers: Load<LayoutModule>[] = [];
    for (let i = appDir.split('/').length; i <= folders.length; i++) {
      const layout = layouts[`${folders.slice(0, i).join('/')}/layout.tsx`];
      if (layout) {
        wrappers.push(layout);
      }
    }
    routes.set(path, { path, page, layouts: wrappers });
  }
  return routes;
}

/** The route of pathname, or null. A slash at the end does not change the match. */
export function matchRoute(routes: Map<string, Route>, pathname: string): Route | null {
  const path = pathname.length > 1 ? pathname.replace(/\/+$/, '') : pathname;
  return routes.get(path || '/') ?? null;
}
