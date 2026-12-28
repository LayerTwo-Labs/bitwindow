import { walletPath } from '@/lib/l1';
import { pageInMode } from '@/lib/mode';
import { chainPath } from '@/lib/sidechains';

export const morePath = '/more';

export const drivechainPath = '/sidechains';

export type ShellPage = 'home' | 'activity' | 'more';

export type NavLink = { id: ShellPage; label: string; href: string };

/** The pages of a chain in the side nav and the phone tab bar. The chain is "" for L1. */
export function chainPages(chain: string): NavLink[] {
  if (chain === '') {
    return [
      { id: 'home', label: 'Home', href: '/' },
      { id: 'activity', label: 'Activity', href: walletPath },
      { id: 'more', label: 'More', href: morePath },
    ];
  }
  return [
    { id: 'home', label: 'Home', href: chainPath(chain) },
    { id: 'more', label: 'More', href: morePath },
  ];
}

/** Where a page stands in the nav. tab is true for a page that the tab bar opens. */
export type NavPlace = { chain: string; drivechain: boolean; page: ShellPage | null; tab: boolean };

const homePaths = ['/send', '/receive'];

export function navPlace(path: string, chainName: string): NavPlace {
  if (path === '/chain') {
    return { chain: chainName, drivechain: false, page: 'home', tab: true };
  }
  if (path === drivechainPath) {
    return { chain: '', drivechain: true, page: null, tab: true };
  }
  if (path === '/') {
    return { chain: '', drivechain: false, page: 'home', tab: true };
  }
  if (path === walletPath) {
    return { chain: '', drivechain: false, page: 'activity', tab: true };
  }
  if (path === morePath) {
    return { chain: '', drivechain: false, page: 'more', tab: true };
  }
  if (path.startsWith(`${drivechainPath}/`)) {
    return { chain: '', drivechain: true, page: null, tab: false };
  }
  return { chain: '', drivechain: false, page: homePaths.includes(path) ? 'home' : 'more', tab: false };
}

/** The tab page that the back button of a page that is not a tab opens when no history entry is before it. */
export function backPath(path: string): string {
  if (path.startsWith(`${walletPath}/`)) {
    return walletPath;
  }
  if (homePaths.includes(path)) {
    return '/';
  }
  return morePath;
}

export type SearchEntry = { label: string; href: string };

/** The entries of the search that match text, the best match first. */
export function searchPages(entries: SearchEntry[], text: string): SearchEntry[] {
  const query = text.trim().toLowerCase();
  const shown = entries.filter((e) => pageInMode(e.href.split('?')[0]));
  if (query === '') {
    return shown;
  }
  const scored = shown
    .map((e) => {
      const label = e.label.toLowerCase();
      const at = label.indexOf(query);
      const word = label.split(/[^a-z0-9]+/).some((w) => w.startsWith(query));
      return { e, score: at === 0 ? 0 : word ? 1 : at > 0 ? 2 : -1 };
    })
    .filter((s) => s.score >= 0);
  return scored.sort((a, b) => a.score - b.score).map((s) => s.e);
}
