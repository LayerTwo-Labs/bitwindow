import { chainOfSlot } from '@/lib/sidechains';

/** "node" talks to the daemons of one owner. "public" keeps the keys in the browser and talks to a gateway. */
export type AppMode = 'node' | 'public';

export function parseMode(text: string | undefined): AppMode {
  if (text === undefined || text === '' || text === 'node') {
    return 'node';
  }
  if (text === 'public') {
    return 'public';
  }
  throw new Error(`NEXT_PUBLIC_BITWINDOW_MODE must be "node" or "public", not "${text}"`);
}

/** The gateway URL of public mode, such as "https://host" or "https://host/api", with no slash at the end. */
export function parseGatewayUrl(mode: AppMode, text: string | undefined): string {
  if (mode === 'node') {
    return '';
  }
  if (!text) {
    throw new Error('set NEXT_PUBLIC_GATEWAY_URL for NEXT_PUBLIC_BITWINDOW_MODE=public');
  }
  const url = new URL(text);
  if (url.protocol !== 'https:' && url.hostname !== 'localhost' && url.hostname !== '127.0.0.1') {
    throw new Error(`NEXT_PUBLIC_GATEWAY_URL must use https, not ${url.protocol}`);
  }
  return `${url.origin}${url.pathname.replace(/\/+$/, '')}`;
}

export const appMode: AppMode = parseMode(process.env.NEXT_PUBLIC_BITWINDOW_MODE);

export const gatewayUrl: string = parseGatewayUrl(appMode, process.env.NEXT_PUBLIC_GATEWAY_URL);

export const publicMode = appMode === 'public';

/** The pages of public mode. The others need a wallet or a node on the server. */
export const publicPaths: ReadonlySet<string> = new Set([
  '/',
  '/wallet',
  '/wallet/generate',
  '/wallet/paste-seed',
  '/send',
  '/receive',
  '/sidechains',
  '/chain',
  '/explorer',
  '/more',
  '/settings',
  '/hash-calculator',
  '/converter',
  '/learn',
  '/merchants',
  '/price',
]);

/** True when the page exists in mode. */
export function pageInMode(path: string, mode: AppMode = appMode): boolean {
  return mode === 'node' || publicPaths.has(path);
}

/** The chains of the browser wallet. */
export const webChains = ['l1', 'thunder', 'truthcoin', 'coinshift', 'bitnames'] as const;

export type WebChain = (typeof webChains)[number];

export type WebSidechain = Exclude<WebChain, 'l1'>;

function isWebChain(name: string): name is WebChain {
  return (webChains as readonly string[]).includes(name);
}

/** The chains of NEXT_PUBLIC_BITWINDOW_CHAINS, a comma list. No list means every chain. */
export function parseChains(mode: AppMode, text: string | undefined): ReadonlySet<WebChain> {
  if (text === undefined || text.trim() === '') {
    return new Set(webChains);
  }
  if (mode === 'node') {
    throw new Error('NEXT_PUBLIC_BITWINDOW_CHAINS applies only to NEXT_PUBLIC_BITWINDOW_MODE=public');
  }
  const chains = new Set<WebChain>();
  for (const part of text.split(',')) {
    const name = part.trim();
    if (!isWebChain(name)) {
      throw new Error(`NEXT_PUBLIC_BITWINDOW_CHAINS has the unknown chain "${name}", use ${webChains.join(', ')}`);
    }
    chains.add(name);
  }
  if (!chains.has('l1')) {
    throw new Error('NEXT_PUBLIC_BITWINDOW_CHAINS must hold l1');
  }
  return chains;
}

/** The sidechains in chains. */
export function sidechainsOf(chains: ReadonlySet<WebChain>): ReadonlySet<WebSidechain> {
  return new Set(webChains.filter((c): c is WebSidechain => c !== 'l1' && chains.has(c)));
}

/** The sidechains of the browser wallet that this build shows. Node mode has every one. */
export const publicChains: ReadonlySet<WebSidechain> = sidechainsOf(
  parseChains(appMode, process.env.NEXT_PUBLIC_BITWINDOW_CHAINS),
);

/** True when the build shows the sidechain of the browser wallet. */
export function sidechainShown(chain: WebSidechain): boolean {
  return publicChains.has(chain);
}

/** True when mode shows the sidechain binary of that name. */
export function chainInMode(name: string, mode: AppMode = appMode, chains: ReadonlySet<WebSidechain> = publicChains): boolean {
  return mode === 'node' || (isWebChain(name) && name !== 'l1' && chains.has(name));
}

/** True when the wallet of mode can move coins to the sidechain in slot. */
export function slotInMode(slot: number, mode: AppMode = appMode): boolean {
  return chainInMode(chainOfSlot(slot), mode);
}

/** True when the page exists in mode. chainName is the name parameter of the sidechain page. */
export function routeInMode(path: string, chainName: string, mode: AppMode = appMode, chains: ReadonlySet<WebSidechain> = publicChains): boolean {
  return pageInMode(path, mode) && (path !== '/chain' || chainInMode(chainName, mode, chains));
}

/** An action of the wallet setup and the wallet menu. */
export type WalletAction = 'create' | 'generate' | 'pasteSeed' | 'importDescriptor' | 'encryption' | 'edit' | 'backup';

/** The browser wallet makes wallets from a seed phrase only, and has no password. */
const publicWalletActions = new Set<WalletAction>(['generate', 'pasteSeed']);

/** True when the wallet action exists in mode. */
export function walletActionInMode(action: WalletAction, mode: AppMode = appMode): boolean {
  return mode === 'node' || publicWalletActions.has(action);
}

/** A payment that only the node wallet builds: a fee bump or CPFP child, or a coin news post, comment or reaction. */
export type NodePayment = 'feeBump' | 'news';

const publicPayments: ReadonlySet<NodePayment> = new Set(['news']);

/** True when the wallet of mode builds the payment. */
export function paymentInMode(payment: NodePayment, mode: AppMode = appMode): boolean {
  return mode === 'node' || publicPayments.has(payment);
}

/** A Truthcoin page or action that needs the node wallet. */
export type TruthcoinNodeFeature = 'channels' | 'simulator' | 'importKey' | 'createMarket';

const publicTruthcoinFeatures: ReadonlySet<TruthcoinNodeFeature> = new Set();

/** True when the Truthcoin feature exists in mode. */
export function truthcoinFeatureInMode(feature: TruthcoinNodeFeature, mode: AppMode = appMode): boolean {
  return mode === 'node' || publicTruthcoinFeatures.has(feature);
}
