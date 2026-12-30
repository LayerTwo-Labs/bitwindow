import { chainOfSlot } from '@/lib/sidechains';
import type { ChainId } from '@/lib/wallet/types';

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

/** The gateway origin of public mode, with no slash at the end. */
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
  return url.origin;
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

/** The sidechains of public mode: the sidechains of the browser wallet. */
export const publicChains: ReadonlySet<string> = new Set<Exclude<ChainId, 'l1'> | 'truthcoin' | 'coinshift' | 'bitnames'>([
  'thunder',
  'truthcoin',
  'coinshift',
  'bitnames',
]);

export function chainInMode(name: string, mode: AppMode = appMode): boolean {
  return mode === 'node' || publicChains.has(name);
}

/** True when the wallet of mode can move coins to the sidechain in slot. */
export function slotInMode(slot: number, mode: AppMode = appMode): boolean {
  return chainInMode(chainOfSlot(slot), mode);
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
