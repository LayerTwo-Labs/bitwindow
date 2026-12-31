import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import type { ReactNode } from 'react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { HomepageView, useHomepage, WidgetLibraryPanel } from '@/components/homepage';
import {
  addWidget,
  coverIds,
  currentSize,
  defaultHomepage,
  homepageKey,
  homepageRows,
  moveWidget,
  parseHomepage,
  readHomepage,
  removeWidget,
  storeHomepage,
  type WidgetConfig,
  widgetCatalog,
  widgetGroups,
} from '@/lib/homepage';
import { ecash } from '@/lib/ticker';

vi.mock('@/components/overview', () => ({
  QuoteBar: () => <div>quote widget</div>,
  FireplaceStrip: () => <div>stats widget</div>,
  ChainActivityCard: () => <div>chain widget</div>,
  SoftForksCard: () => <div>forks widget</div>,
}));
vi.mock('@/components/coin-news', () => ({ CoinNewsSection: () => <div>news widget</div> }));
vi.mock('@/components/drivechain-events', () => ({
  DrivechainActivitySection: () => <div>drivechain widget</div>,
  DrivechainEventReceipt: () => null,
}));
vi.mock('@/components/home-stats', () => ({
  HomeStatCards: () => <div>stat cards</div>,
  LatestBlocksPanel: () => null,
  MempoolPanel: () => null,
}));
vi.mock('@/components/home-panels', () => ({
  HomePanelsProvider: ({ children }: { children: ReactNode }) => children,
  useHomePanels: () => ({ show: () => {}, manageTopics: () => {} }),
  useHomePanelState: () => ({}),
}));
vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ push: vi.fn(), replace: vi.fn() }), usePathname: () => '/' }));
vi.mock('@/lib/queries', async (original) => ({
  ...(await original<typeof import('@/lib/queries')>()),
  useNetwork: () => ({ id: 'regtest', ticker: ecash }),
}));
vi.mock('@/components/latest-chain', () => ({
  LatestBlocksCard: () => <div>latest blocks widget</div>,
  LatestTransactionsCard: () => <div>latest transactions widget</div>,
}));
vi.mock('@/components/mempool-card', () => ({ MempoolCard: () => <div>mempool widget</div> }));
vi.mock('@/components/block-explorer', () => ({ BlockExplorer: () => <div>explorer widget</div> }));
vi.mock('@/components/graffiti', () => ({ GraffitiCard: () => <div>graffiti widget</div> }));
vi.mock('@/components/deniability', () => ({ DeniabilityCard: () => <div>deniability widget</div> }));
vi.mock('@/components/sidechains', () => ({ SidechainsCompact: () => <div>sidechains widget</div> }));
vi.mock('@/components/network', () => ({
  NetworkTrafficCard: () => <div>traffic widget</div>,
  NetworkStatsCard: () => <div>network stats widget</div>,
  PeersCard: () => <div>peers widget</div>,
}));

afterEach(() => {
  cleanup();
  window.localStorage.clear();
});

function Harness() {
  const [draft, setDraft] = useState<WidgetConfig[] | null>(null);
  const [library, setLibrary] = useState(false);
  const saved = useHomepage();
  return (
    <>
      <HomepageView
        draft={draft}
        onDraft={setDraft}
        onAddWidget={() => setLibrary(true)}
        footer={
          <button type="button" onClick={() => setDraft([...saved])}>
            Edit homepage
          </button>
        }
      />
      {library && draft && (
        <WidgetLibraryPanel
          widgets={draft}
          onAdd={(id, size) => {
            setDraft(addWidget(draft, id, size));
            setLibrary(false);
          }}
          onClose={() => setLibrary(false)}
        />
      )}
    </>
  );
}

const view = () => render(<Harness />);
const press = (name: string) => fireEvent.click(screen.getByRole('button', { name }));
const saved = () => JSON.parse(window.localStorage.getItem(homepageKey) ?? '{}').widgets;

describe('HomepageView', () => {
  it('shows the full Coin News with the chain cards, and hides the widgets it holds', () => {
    view();
    for (const text of ['news widget', 'drivechain widget', 'stat cards']) {
      expect(screen.getByText(text)).toBeTruthy();
    }
    for (const text of ['quote widget', 'latest blocks widget', 'latest transactions widget', 'forks widget']) {
      expect(screen.queryByText(text)).toBeNull();
    }
  });

  it('shows the quotes in edit mode, removes them and saves on Done', () => {
    view();
    press('Edit homepage');
    expect(screen.queryByRole('button', { name: 'Edit homepage' })).toBeNull();
    expect(screen.queryByText('forks widget')).toBeNull();
    press('Remove Quotes');
    expect(screen.queryByText('quote widget')).toBeNull();
    expect(window.localStorage.getItem(homepageKey)).toBeNull();
    press('Done');
    expect(saved().map((w: { widgetId: string }) => w.widgetId)).toEqual(['coin_news', 'latest_transactions', 'latest_blocks', 'soft_forks']);
    expect(screen.getByRole('button', { name: 'Edit homepage' })).toBeTruthy();
  });

  it('shows the mempool, explorer and latest chain widgets', () => {
    const widgets = ['mempool', 'latest_blocks', 'latest_transactions', 'block_explorer', 'graffiti_explorer'].map((widgetId) => ({ widgetId }));
    window.localStorage.setItem(homepageKey, JSON.stringify({ widgets }));
    view();
    for (const text of ['mempool widget', 'latest blocks widget', 'latest transactions widget', 'explorer widget', 'graffiti widget']) {
      expect(screen.getByText(text)).toBeTruthy();
    }
  });

  it('adds a widget in the size the user picks', () => {
    window.localStorage.setItem(homepageKey, JSON.stringify({ widgets: [{ widgetId: 'quote_bar' }] }));
    view();
    press('Edit homepage');
    press('Add Widget');
    const library = screen.getByRole('region', { name: 'Add Widget' });
    expect(within(library).getByText('Quotes')).toBeTruthy();
    expect(within(library).queryByRole('button', { name: 'Quotes' })).toBeNull();
    fireEvent.click(within(library).getByRole('button', { name: 'Soft Forks' }));
    const size = screen.getByRole('region', { name: 'Soft Forks' });
    fireEvent.click(within(size).getByRole('tab', { name: 'Full Width' }));
    fireEvent.click(within(size).getByRole('button', { name: 'Add' }));
    expect(screen.queryByRole('region', { name: 'Soft Forks' })).toBeNull();
    press('Done');
    expect(saved()).toEqual([{ widgetId: 'quote_bar' }, { widgetId: 'soft_forks', size: 'full' }]);
  });

  it('shows the Deniability widget at full width', () => {
    window.localStorage.setItem(homepageKey, JSON.stringify({ widgets: [{ widgetId: 'deniability' }] }));
    view();
    expect(screen.getByText('deniability widget')).toBeTruthy();
    expect(homepageRows([{ widgetId: 'deniability' }], false)[0][0].size).toBe('full');
  });

  it('moves a dragged widget into the place of the target', () => {
    window.localStorage.setItem(
      homepageKey,
      JSON.stringify({ widgets: [{ widgetId: 'quote_bar' }, { widgetId: 'fireplace_stats' }] }),
    );
    view();
    press('Edit homepage');
    const stats = screen.getByRole('group', { name: 'Dashboard Stats' });
    const quotes = screen.getByRole('group', { name: 'Quotes' });
    stats.getBoundingClientRect = () => new DOMRect(0, 100, 300, 80);
    document.elementFromPoint = () => quotes;
    fireEvent.pointerDown(stats, { button: 0, pointerType: 'mouse', clientX: 10, clientY: 110 });
    fireEvent.pointerMove(window, { clientX: 10, clientY: 10 });
    fireEvent.pointerUp(window);
    press('Done');
    expect(saved()).toEqual([{ widgetId: 'fireplace_stats' }, { widgetId: 'quote_bar' }]);
  });
});

describe('homepage', () => {
  const info = (id: string) => widgetCatalog.find((w) => w.id === id) ?? widgetCatalog[0];

  it('pairs half-width widgets and gives bars and full widgets a row', () => {
    const widgets = ['quote_bar', 'fireplace_stats', 'coin_news', 'latest_blocks', 'chain_activity', 'soft_forks'].map((widgetId) => ({
      widgetId,
    }));
    const rows = homepageRows(widgets, false).map((r) => r.map((e) => e.info.id));
    expect(rows).toEqual([['quote_bar'], ['fireplace_stats'], ['coin_news', 'latest_blocks'], ['chain_activity', 'soft_forks']]);
    expect(homepageRows(widgets, true)).toHaveLength(6);
    expect(homepageRows([{ widgetId: 'gone_widget' }, { widgetId: 'coin_news', size: 'full' }], false)).toEqual([
      [{ info: info('coin_news'), size: 'full' }],
    ]);
  });

  it('adds, resizes, removes and moves widgets', () => {
    let widgets = addWidget([], 'soft_forks', 'half');
    widgets = addWidget(widgets, 'coin_news', 'half');
    widgets = addWidget(widgets, 'soft_forks', 'full');
    expect(widgets).toEqual([
      { widgetId: 'soft_forks', size: 'full' },
      { widgetId: 'coin_news', size: 'half' },
    ]);
    expect(currentSize(widgets, info('soft_forks'))).toBe('full');
    expect(currentSize(widgets, info('quote_bar'))).toBeNull();
    expect(moveWidget(widgets, 'coin_news', 'soft_forks').map((w) => w.widgetId)).toEqual(['coin_news', 'soft_forks']);
    expect(moveWidget(widgets, 'coin_news', 'gone')).toBe(widgets);
    expect(removeWidget(widgets, 'coin_news')).toEqual([{ widgetId: 'soft_forks', size: 'full' }]);
  });

  it('hides the chain widgets only under a full Coin News', () => {
    expect(coverIds(defaultHomepage)).toEqual(['latest_transactions', 'latest_blocks', 'drivechain_activity', 'soft_forks']);
    expect(coverIds([{ widgetId: 'coin_news', size: 'half' }, { widgetId: 'soft_forks' }])).toEqual([]);
    expect(coverIds([{ widgetId: 'soft_forks' }])).toEqual([]);
  });

  it('groups the catalog for the library', () => {
    expect(widgetGroups().map((g) => g.group)).toEqual(['News', 'Chain', 'Network', 'Wallet and sidechains']);
    expect(widgetGroups().find((g) => g.group === 'Wallet and sidechains')?.widgets.map((w) => w.id)).toEqual([
      'sidechains_compact',
      'deniability',
    ]);
    expect(info('sidechains_compact').sizes).toEqual(['half', 'full']);
  });

  it('leaves the node-only widgets out of public mode', () => {
    expect(widgetGroups('public').map((g) => g.group)).toEqual(['News', 'Chain', 'Wallet and sidechains']);
    expect(homepageRows([{ widgetId: 'deniability' }, { widgetId: 'peers_table' }, { widgetId: 'soft_forks' }], false, 'public')).toEqual([
      [{ info: info('soft_forks'), size: 'half' }],
    ]);
  });

  it('reads the app JSON form and falls back to the default', () => {
    expect(parseHomepage(null)).toBe(defaultHomepage);
    expect(parseHomepage('nope')).toBe(defaultHomepage);
    expect(parseHomepage('{"widgets":[{"widgetId":"soft_forks","size":"full"},{"widgetId":"x","size":"huge"},{}]}')).toEqual([
      { widgetId: 'soft_forks', size: 'full' },
      { widgetId: 'x' },
    ]);
  });

  it('stores the widgets with a time', () => {
    storeHomepage([{ widgetId: 'soft_forks' }]);
    const saved = JSON.parse(window.localStorage.getItem(homepageKey) ?? '{}');
    expect(saved.widgets).toEqual([{ widgetId: 'soft_forks' }]);
    expect(typeof saved.lastModified).toBe('string');
    expect(readHomepage()).toEqual([{ widgetId: 'soft_forks' }]);
  });
});
