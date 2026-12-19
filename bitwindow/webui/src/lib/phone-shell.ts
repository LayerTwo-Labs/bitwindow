export type PhoneTab = 'overview' | 'wallet' | 'sidechains' | 'more';

export const morePath = '/more';

export const phoneTabs: { id: PhoneTab; label: string; href: string }[] = [
  { id: 'overview', label: 'Overview', href: '/overview' },
  { id: 'wallet', label: 'Wallet', href: '/' },
  { id: 'sidechains', label: 'Sidechains', href: '/sidechains' },
  { id: 'more', label: 'More', href: morePath },
];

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
  if (path === '/overview') {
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
  if (path === '/chain') {
    return '/sidechains';
  }
  if (path.startsWith('/wallet/')) {
    return '/';
  }
  return morePath;
}
