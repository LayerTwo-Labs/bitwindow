import { type AppMode, appMode, pageInMode } from '@/lib/mode';

export type WidgetSize = 'bar' | 'half' | 'full';

/** One widget on the homepage. No size means the smallest size of the widget. */
export type WidgetConfig = { widgetId: string; size?: WidgetSize };

export type WidgetInfo = {
  id: string;
  name: string;
  /** The sizes of the widget, smallest first. */
  sizes: WidgetSize[];
  group: string;
  subtitle?: string;
  /** The part of a shared row that the widget takes, against the other half-width widget. */
  weight: number;
  /** The page whose data the widget shows. The widget exists only in the modes of that page. */
  page?: string;
};

export type WidgetEntry = { info: WidgetInfo; size: WidgetSize };

export const homepageKey = 'bitwindow.homepage';

export const widgetCatalog: WidgetInfo[] = [
  { id: 'quote_bar', name: 'Quotes', sizes: ['bar'], group: 'News', weight: 1 },
  { id: 'coin_news', name: 'Coin News', sizes: ['half', 'full'], group: 'News', weight: 1 },
  { id: 'fireplace_stats', name: 'Dashboard Stats', sizes: ['full'], group: 'Chain', weight: 1 },
  { id: 'chain_activity', name: 'Latest Chain Activity', sizes: ['half', 'full'], group: 'Chain', weight: 2 },
  { id: 'latest_transactions', name: 'Latest Transactions', sizes: ['half', 'full'], group: 'Chain', weight: 1 },
  { id: 'latest_blocks', name: 'Latest Blocks', sizes: ['half', 'full'], group: 'Chain', weight: 1 },
  { id: 'mempool', name: 'Mempool', sizes: ['full'], group: 'Chain', weight: 1 },
  { id: 'block_explorer', name: 'Block Explorer', sizes: ['full'], group: 'Chain', weight: 1 },
  {
    id: 'graffiti_explorer',
    name: 'Graffiti Explorer',
    sizes: ['full'],
    group: 'Chain',
    subtitle: 'Browse blockchain graffiti and OP_RETURN data',
    weight: 1,
  },
  { id: 'network_traffic', name: 'Network Traffic', sizes: ['half', 'full'], group: 'Network', subtitle: 'Bandwidth over time', weight: 1, page: '/network' },
  { id: 'network_stats', name: 'Network Stats', sizes: ['half', 'full'], group: 'Network', subtitle: 'Connection summary', weight: 1, page: '/network' },
  { id: 'peers_table', name: 'Connected Peers', sizes: ['full'], group: 'Network', weight: 1, page: '/network' },
  { id: 'soft_forks', name: 'Soft Forks', sizes: ['half', 'full'], group: 'Chain', weight: 1 },
  { id: 'drivechain_activity', name: 'Drivechain Activity', sizes: ['full'], group: 'Chain', weight: 1 },
  { id: 'sidechains_compact', name: 'Sidechains', sizes: ['half', 'full'], group: 'Wallet and sidechains', weight: 1 },
  { id: 'deniability', name: 'Deniability', sizes: ['full'], group: 'Wallet and sidechains', weight: 1, page: '/deniability' },
];

const catalog = new Map(widgetCatalog.map((w) => [w.id, w]));

export function widgetInMode(info: WidgetInfo, mode: AppMode = appMode): boolean {
  return info.page === undefined || pageInMode(info.page, mode);
}

export const defaultHomepage: WidgetConfig[] = [
  { widgetId: 'quote_bar' },
  { widgetId: 'coin_news', size: 'full' },
  { widgetId: 'latest_transactions' },
  { widgetId: 'latest_blocks' },
  { widgetId: 'soft_forks' },
];

const coinNewsCovers = ['latest_transactions', 'latest_blocks', 'drivechain_activity', 'soft_forks'];

/** The widgets that another widget on the homepage shows inside it: the full Coin News holds the chain widgets. */
export function coverIds(widgets: WidgetConfig[]): string[] {
  const news = widgets.find((w) => w.widgetId === 'coin_news');
  const info = catalog.get('coin_news');
  return news && info && sizeOf(info, news) === 'full' ? coinNewsCovers : [];
}

export const sizeLabel: Record<WidgetSize, string> = { bar: 'Bar', half: 'Half Width', full: 'Full Width' };

export function sizeOf(info: WidgetInfo, config: WidgetConfig): WidgetSize {
  return config.size && info.sizes.includes(config.size) ? config.size : info.sizes[0];
}

/** The size of the widget on the homepage, or null when the homepage does not show it. */
export function currentSize(widgets: WidgetConfig[], info: WidgetInfo): WidgetSize | null {
  const config = widgets.find((w) => w.widgetId === info.id);
  return config ? sizeOf(info, config) : null;
}

/** The widgets of the catalog, by library group, in catalog order. */
export function widgetGroups(mode: AppMode = appMode): { group: string; widgets: WidgetInfo[] }[] {
  const groups: { group: string; widgets: WidgetInfo[] }[] = [];
  for (const info of widgetCatalog.filter((w) => widgetInMode(w, mode))) {
    const last = groups.find((g) => g.group === info.group);
    if (last) {
      last.widgets.push(info);
    } else {
      groups.push({ group: info.group, widgets: [info] });
    }
  }
  return groups;
}

/** Two half-width widgets share a row. A bar or a full-width widget takes a row alone, and on a phone every widget does. */
export function homepageRows(widgets: WidgetConfig[], oneColumn: boolean, mode: AppMode = appMode): WidgetEntry[][] {
  const rows: WidgetEntry[][] = [];
  let pair: WidgetEntry[] | null = null;
  for (const config of widgets) {
    const info = catalog.get(config.widgetId);
    if (!info || !widgetInMode(info, mode)) {
      continue;
    }
    const entry = { info, size: sizeOf(info, config) };
    if (oneColumn || entry.size !== 'half') {
      if (pair) {
        rows.push(pair);
      }
      pair = null;
      rows.push([entry]);
      continue;
    }
    if (pair) {
      rows.push([...pair, entry]);
      pair = null;
    } else {
      pair = [entry];
    }
  }
  if (pair) {
    rows.push(pair);
  }
  return rows;
}

/** Puts the widget at the bottom, or changes its size when it is on the homepage. */
export function addWidget(widgets: WidgetConfig[], widgetId: string, size: WidgetSize): WidgetConfig[] {
  const next = { widgetId, size };
  return widgets.some((w) => w.widgetId === widgetId)
    ? widgets.map((w) => (w.widgetId === widgetId ? next : w))
    : [...widgets, next];
}

export function removeWidget(widgets: WidgetConfig[], widgetId: string): WidgetConfig[] {
  return widgets.filter((w) => w.widgetId !== widgetId);
}

/** Moves the dragged widget into the place of the target widget. */
export function moveWidget(widgets: WidgetConfig[], dragged: string, target: string): WidgetConfig[] {
  const from = widgets.findIndex((w) => w.widgetId === dragged);
  const to = widgets.findIndex((w) => w.widgetId === target);
  if (from < 0 || to < 0 || from === to) {
    return widgets;
  }
  const next = [...widgets];
  next.splice(to, 0, ...next.splice(from, 1));
  return next;
}

/** The saved widgets, in the JSON form of the app setting. A missing or bad value gives the default homepage. */
export function parseHomepage(text: string | null): WidgetConfig[] {
  if (text === null) {
    return defaultHomepage;
  }
  let raw: unknown;
  try {
    raw = JSON.parse(text);
  } catch {
    return defaultHomepage;
  }
  const list = (raw as { widgets?: unknown } | null)?.widgets;
  if (!Array.isArray(list)) {
    return defaultHomepage;
  }
  const widgets: WidgetConfig[] = [];
  for (const item of list) {
    const { widgetId, size } = (item ?? {}) as { widgetId?: unknown; size?: unknown };
    if (typeof widgetId !== 'string') {
      continue;
    }
    widgets.push(size === 'bar' || size === 'half' || size === 'full' ? { widgetId, size } : { widgetId });
  }
  return widgets;
}

const listeners = new Set<() => void>();
let cachedText: string | null = null;
let cached: WidgetConfig[] = defaultHomepage;

export function readHomepage(): WidgetConfig[] {
  const text = window.localStorage.getItem(homepageKey);
  if (text !== cachedText) {
    cachedText = text;
    cached = parseHomepage(text);
  }
  return cached;
}

export function storeHomepage(widgets: WidgetConfig[]): void {
  window.localStorage.setItem(homepageKey, JSON.stringify({ widgets, lastModified: new Date().toISOString() }));
  for (const l of listeners) {
    l();
  }
}

export function subscribeHomepage(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}
