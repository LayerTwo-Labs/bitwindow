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
const publicPaths = new Set([
  '/',
  '/sidechains',
  '/chain',
  '/explorer',
  '/more',
  '/settings',
  '/hash-calculator',
  '/converter',
  '/learn',
  '/merchants',
]);

/** True when the page exists in mode. */
export function pageInMode(path: string, mode: AppMode = appMode): boolean {
  return mode === 'node' || publicPaths.has(path);
}

/** The sidechains of public mode. */
export const publicChains = new Set(['thunder']);

export function chainInMode(name: string, mode: AppMode = appMode): boolean {
  return mode === 'node' || publicChains.has(name);
}
