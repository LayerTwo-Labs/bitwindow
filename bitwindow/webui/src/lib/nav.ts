import { walletPath } from '@/lib/l1';
import { type AppMode, appMode, pageInMode, publicChains, publicPaths } from '@/lib/mode';
import { chainPath } from '@/lib/sidechains';
import type { WithdrawalView } from '@/lib/withdrawal-explorer';

export const morePath = '/more';

export const drivechainPath = '/sidechains';

/** The M4 Explorer and the withdrawal admin of the Drivechain page. */
export const withdrawalAdminPath = '/sidechains/withdrawal-admin';

export type ShellPage = 'home' | 'activity' | 'more';

export type NavLink = { id: ShellPage; label: string; href: string };

/** The More page of a sidechain. */
export function chainMorePath(chain: string): string {
  return `${chainPath(chain)}&tab=more`;
}

/** The Activity page of a sidechain. */
export function chainActivityPath(chain: string): string {
  return `${chainPath(chain)}&tab=activity`;
}

export const coinshiftSwapsPath = `${chainPath('coinshift')}&tab=swaps`;

/** The Withdrawal Explorer page of a sidechain, at one of its views. */
export function chainWithdrawalsPath(chain: string, view: WithdrawalView = 'bundle'): string {
  return `${chainPath(chain)}&tab=withdrawals${view === 'next' ? '&view=next' : ''}`;
}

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
    { id: 'activity', label: 'Activity', href: chainActivityPath(chain) },
    { id: 'more', label: 'More', href: chainMorePath(chain) },
  ];
}

/** Where a page stands in the nav. */
export type NavPlace = { chain: string; drivechain: boolean; page: ShellPage | null };

export const pricePath = '/price';

const homePaths = ['/send', '/receive', pricePath];

/** view is the tab parameter of a sidechain page, else the view parameter. Every page of a sidechain but Home and Activity is under More. */
export function navPlace(path: string, chainName: string, view: string | null): NavPlace {
  if (path === '/chain' && view === 'activity') {
    return { chain: chainName, drivechain: false, page: 'activity' };
  }
  if (path === '/chain') {
    const more = view === 'more' || view === 'withdrawals' || (view !== null && chainName === 'truthcoin');
    return { chain: chainName, drivechain: false, page: more ? 'more' : 'home' };
  }
  if (path === drivechainPath && view === 'starters') {
    return { chain: '', drivechain: false, page: 'more' };
  }
  if (path === drivechainPath) {
    return { chain: '', drivechain: true, page: null };
  }
  if (path === '/') {
    return { chain: '', drivechain: false, page: 'home' };
  }
  if (path === walletPath) {
    return { chain: '', drivechain: false, page: 'activity' };
  }
  if (path === morePath) {
    return { chain: '', drivechain: false, page: 'more' };
  }
  if (path.startsWith(`${drivechainPath}/`)) {
    return { chain: '', drivechain: true, page: null };
  }
  return { chain: '', drivechain: false, page: homePaths.includes(path) ? 'home' : 'more' };
}

/**
 * How a page that is not a tab opens. A window page covers the whole window, also on a desktop, with no side nav
 * and no top bar. A phone page covers the whole screen of a phone, and shows beside the side nav on a desktop.
 */
export type PushedPage = 'window' | 'phone';

const windowPaths = [
  '/address-book',
  '/debug',
  '/settings/conf',
  `${walletPath}/create`,
  `${walletPath}/generate`,
  `${walletPath}/paste-seed`,
];

const phonePaths = ['/censorship', `${drivechainPath}/withdrawal-admin`, pricePath];

/** How the page opens, or null for a page that shows in the shell. */
export function pushedPage(path: string, view: string | null): PushedPage | null {
  if (windowPaths.includes(path)) {
    return 'window';
  }
  if (phonePaths.includes(path) || (path === drivechainPath && view === 'activation')) {
    return 'phone';
  }
  return null;
}

/** True for a page that covers the whole window or screen, with no nav around it. */
export function coversWindow(pushed: PushedPage | null, phone: boolean): boolean {
  return pushed === 'window' || (pushed === 'phone' && phone);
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

const walletPages = new Set([
  '/wallet',
  '/send',
  '/receive',
  '/addresses',
  '/utxos',
  '/checks',
  '/timestamps',
  '/deniability',
  '/consolidate',
  '/bitdrive',
  '/multisig',
  '/psbt-signer',
  '/wallet/create',
]);

/** True for a page that shows the no wallet card while the node has no wallet. */
export function needsWallet(path: string): boolean {
  return walletPages.has(path);
}

/** The pages that the shell loads ahead in mode: every page, the M4 Explorer and each chain tab of public mode. Node mode has none. */
export function warmPaths(mode: AppMode = appMode): string[] {
  if (mode === 'node') {
    return [];
  }
  const chains = [...publicChains].flatMap((c) => chainPages(c).map((p) => p.href));
  return [...[...publicPaths].filter((p) => p !== '/chain'), withdrawalAdminPath, ...chains];
}
