import { chainPath } from '@/lib/sidechains';

export type PhoneTab = 'overview' | 'wallet' | 'sidechains' | 'more';

export const morePath = '/more';

export type PhoneTabLink = { id: PhoneTab; label: string; href: string };

const moreTab: PhoneTabLink = { id: 'more', label: 'More', href: morePath };

const l1Tabs: PhoneTabLink[] = [
  { id: 'overview', label: 'Overview', href: '/overview' },
  { id: 'wallet', label: 'Wallet', href: '/' },
  { id: 'sidechains', label: 'Sidechains', href: '/sidechains' },
  moreTab,
];

/** The phone tabs of a chain: the L1 tabs for "", else the pages of that sidechain and More. */
export function chainTabs(chain: string): PhoneTabLink[] {
  if (chain === '') {
    return l1Tabs;
  }
  return [{ id: 'overview', label: 'Overview', href: chainPath(chain) }, moreTab];
}

const walletTabPaths = [
  '/',
  '/send',
  '/receive',
  '/checks',
  '/timestamps',
  '/utxos',
  '/network',
  '/explorer',
  '/mining',
  '/pools',
  '/logs',
  '/console',
];

/** The phone tab of a tab page, or null for a page that is not a tab. */
export function phoneTab(path: string): PhoneTab | null {
  if (path === '/overview' || path === '/chain') {
    return 'overview';
  }
  if (path === '/sidechains') {
    return 'sidechains';
  }
  if (path === morePath) {
    return 'more';
  }
  return walletTabPaths.includes(path) ? 'wallet' : null;
}

/** The tab page that the back button of a page that is not a tab opens when no history entry is before it. */
export function backPath(path: string): string {
  if (path.startsWith('/wallet/')) {
    return '/';
  }
  return morePath;
}
