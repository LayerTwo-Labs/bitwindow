import { create } from '@bufbuild/protobuf';
import { createRouterTransport } from '@connectrpc/connect';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { useEffect } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { AllChainsCard } from '@/components/all-chains';
import { MorePage, moreGroups } from '@/components/more';
import { Settings } from '@/components/settings';
import { Shell } from '@/components/shell';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import {
  BinaryStatusMsgSchema,
  BinaryType,
  GetSyncStatusResponseSchema,
  OrchestratorService,
  SidechainType,
} from '@/gen/orchestrator/v1/orchestrator_pb';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { backPath, chainPages, coversWindow, navPlace, pushedPage, searchPages } from '@/lib/nav';
import { RpcProvider } from '@/lib/rpc';
import { railChains } from '@/lib/sidechains';
import { storeSession } from '@/lib/token';

const nav = vi.hoisted(() => ({ path: '/', params: '', push: vi.fn(), replace: vi.fn(), back: vi.fn() }));

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: nav.push, replace: nav.replace, back: nav.back }),
  usePathname: () => nav.path,
  useSearchParams: () => new URLSearchParams(nav.params),
}));

function setWidth(phone: boolean) {
  vi.spyOn(window, 'matchMedia').mockImplementation(
    (query: string) =>
      ({
        matches: phone && query === '(max-width: 639px)',
        media: query,
        addEventListener: () => {},
        removeEventListener: () => {},
      }) as unknown as MediaQueryList,
  );
}

const thunder = create(BinaryStatusMsgSchema, {
  name: 'thunder',
  displayName: 'Thunder',
  chainLayer: 2,
  slot: 9,
  connected: true,
});

const bitnames = create(BinaryStatusMsgSchema, { name: 'bitnames', displayName: 'BitNames', chainLayer: 2, slot: 2 });
const zside = create(BinaryStatusMsgSchema, { name: 'zside', displayName: 'zSide', chainLayer: 2, slot: 98, initializing: true });
const photon = create(BinaryStatusMsgSchema, { name: 'photon', displayName: 'Photon', chainLayer: 2, slot: 99 });
const bitcoind = create(BinaryStatusMsgSchema, { name: 'bitcoind', chainLayer: 1, connected: true });
const enforcer = create(BinaryStatusMsgSchema, { name: 'enforcer', chainLayer: 1, connected: true });

const transport = createRouterTransport(({ service }) => {
  service(OrchestratorService, {
    getDatadirNetwork: () => ({ selectedId: 'signet', selectedName: 'eCash' }),
    getSidechainBalance: (req) =>
      req.sidechain === BinaryType.ZSIDE ? { confirmedSats: 25_000_000n, pendingSats: 1_000_000n } : { confirmedSats: 0n },
    async *watchBinaries() {
      yield { binaries: [zside, bitcoind, thunder, enforcer, bitnames, photon] };
      await new Promise(() => {});
    },
    async *watchSyncStatus() {
      yield {
        status: create(GetSyncStatusResponseSchema, {
          mainchain: { blocks: 48213, headers: 48213 },
          enforcer: { blocks: 48200, headers: 48213 },
          sidechains: [{ type: SidechainType.THUNDER, sync: { blocks: 9870 } }],
        }),
      };
      await new Promise(() => {});
    },
  });
  service(BitcoinConfService, {
    listNetworks: () => ({
      networks: [
        { id: 'regtest', network: 'regtest', displayName: 'Regtest', isCurrent: true },
        { id: 'signet', network: 'signet', displayName: 'Signet', isCurrent: false },
      ],
    }),
  });
  service(DrivechainService, {
    listSidechains: () => ({ sidechains: [{ slot: 2, title: 'BitNames' }, { slot: 9, title: 'Thunder' }] }),
  });
  service(WalletManagerService, {
    getWalletStatus: () => ({ state: WalletState.UNLOCKED }),
    listWallets: () => ({ wallets: [{ id: 'w1', name: 'wallet1' }], activeWalletId: 'w1' }),
    getBalance: () => ({ confirmedSats: 0, unconfirmedSats: 0, immatureSats: 100_000_000 }),
  });
  service(ThunderService, {
    getBalance: () => ({ totalSats: 50_000_000n, availableSats: 0n }),
  });
  service(BitwindowdService, { getPrice: () => ({ usd: 15.62 }) });
});

function walletsTransport(activeWalletId: string) {
  return createRouterTransport(({ service }) => {
    service(OrchestratorService, {
      getDatadirNetwork: () => ({ selectedId: 'signet', selectedName: 'eCash' }),
      async *watchBinaries() {
        yield { binaries: [bitcoind, thunder, enforcer] };
        await new Promise(() => {});
      },
    });
    service(WalletManagerService, {
      getWalletStatus: () => ({ state: WalletState.UNLOCKED }),
      listWallets: () => ({
        activeWalletId,
        wallets: [
          { id: 'w1', name: 'wallet1' },
          { id: 'w2', name: 'Savings' },
          { id: 'w3', name: 'Cold storage', watchOnly: true },
        ],
      }),
      getBalance: () => ({ confirmedSats: 50_000_000 }),
    });
  });
}

const lockedTransport = createRouterTransport(({ service }) => {
  service(OrchestratorService, {
    getDatadirNetwork: () => ({ selectedId: 'signet', selectedName: 'eCash' }),
  });
  service(WalletManagerService, {
    getWalletStatus: () => ({ state: WalletState.LOCKED }),
  });
});

const noWalletTransport = createRouterTransport(({ service }) => {
  service(OrchestratorService, {
    getDatadirNetwork: () => ({ selectedId: 'signet', selectedName: 'eCash' }),
  });
  service(WalletManagerService, {
    getWalletStatus: () => ({ state: WalletState.NO_WALLET }),
    listWallets: () => ({ wallets: [] }),
  });
});

function renderShell(path: string, phone: boolean, page = <p>page</p>, rpc = transport, params = '') {
  nav.path = path;
  nav.params = params;
  setWidth(phone);
  return render(
    <RpcProvider transport={rpc} bitwindowdTransport={rpc}>
      <Shell>{page}</Shell>
    </RpcProvider>,
  );
}

const tabBar = () => screen.queryByRole('navigation', { name: 'Tabs' });

beforeEach(() => {
  storeSession({ drivechaind: 't', bitwindowd: 't', bitwindowdUrl: '' });
});

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
  nav.push.mockClear();
  nav.replace.mockClear();
  nav.back.mockClear();
});

describe('nav lib', () => {
  it('opens window pages over the whole window and tool pages over the whole phone screen', () => {
    expect(pushedPage('/address-book', null)).toBe('window');
    expect(pushedPage('/settings/conf', null)).toBe('window');
    expect(pushedPage('/debug', null)).toBe('window');
    expect(pushedPage('/wallet/create', null)).toBe('window');
    expect(pushedPage('/censorship', null)).toBe('phone');
    expect(pushedPage('/sidechains', 'activation')).toBe('phone');
    expect(pushedPage('/wallet', null)).toBeNull();
    expect(pushedPage('/sidechains', null)).toBeNull();
    expect(pushedPage('/utxos', null)).toBeNull();
    expect(coversWindow('window', false)).toBe(true);
    expect(coversWindow('phone', false)).toBe(false);
    expect(coversWindow('phone', true)).toBe(true);
    expect(coversWindow(null, true)).toBe(false);
  });

  it('places a path in the nav', () => {
    expect(navPlace('/', '', null)).toEqual({ chain: '', drivechain: false, page: 'home' });
    expect(navPlace('/wallet', '', null)).toEqual({ chain: '', drivechain: false, page: 'activity' });
    expect(navPlace('/more', '', null)).toEqual({ chain: '', drivechain: false, page: 'more' });
    expect(navPlace('/sidechains', '', null)).toEqual({ chain: '', drivechain: true, page: null });
    expect(navPlace('/chain', 'thunder', null)).toEqual({ chain: 'thunder', drivechain: false, page: 'home' });
    expect(navPlace('/send', '', null)).toEqual({ chain: '', drivechain: false, page: 'home' });
    expect(navPlace('/utxos', '', null)).toEqual({ chain: '', drivechain: false, page: 'more' });
    expect(navPlace('/sidechains/withdrawal-admin', '', null)).toEqual({ chain: '', drivechain: true, page: null });
    expect(navPlace('/sidechains', '', 'starters')).toEqual({ chain: '', drivechain: false, page: 'more' });
    expect(navPlace('/sidechains', '', 'activity')).toEqual({ chain: '', drivechain: true, page: null });
    expect(navPlace('/addresses', '', null)).toEqual({ chain: '', drivechain: false, page: 'more' });
    expect(navPlace('/chain', 'truthcoin', null)).toEqual({ chain: 'truthcoin', drivechain: false, page: 'home' });
    expect(navPlace('/chain', 'truthcoin', 'markets')).toEqual({ chain: 'truthcoin', drivechain: false, page: 'more' });
    expect(navPlace('/chain', 'truthcoin', 'more')).toEqual({ chain: 'truthcoin', drivechain: false, page: 'more' });
    expect(navPlace('/chain', 'thunder', 'more')).toEqual({ chain: 'thunder', drivechain: false, page: 'more' });
    expect(navPlace('/chain', 'thunder', 'activity')).toEqual({ chain: 'thunder', drivechain: false, page: 'activity' });
    expect(navPlace('/chain', 'truthcoin', 'activity')).toEqual({ chain: 'truthcoin', drivechain: false, page: 'activity' });
  });

  it('sends the back button to the page that opens the page', () => {
    expect(backPath('/wallet/create')).toBe('/wallet');
    expect(backPath('/send')).toBe('/');
    expect(backPath('/address-book')).toBe('/more');
    expect(backPath('/settings/conf')).toBe('/more');
  });

  it('gives each chain its pages', () => {
    expect(chainPages('').map((t) => [t.label, t.href])).toEqual([
      ['Home', '/'],
      ['Activity', '/wallet'],
      ['More', '/more'],
    ]);
    expect(chainPages('thunder').map((t) => [t.label, t.href])).toEqual([
      ['Home', '/chain?name=thunder'],
      ['Activity', '/chain?name=thunder&tab=activity'],
      ['More', '/chain?name=thunder&tab=more'],
    ]);
    expect(chainPages('truthcoin').map((t) => [t.label, t.href])).toEqual([
      ['Home', '/chain?name=truthcoin'],
      ['Activity', '/chain?name=truthcoin&tab=activity'],
      ['More', '/chain?name=truthcoin&tab=more'],
    ]);
  });

  it('finds pages by the start of a word first', () => {
    const entries = [
      { label: 'Address Book', href: '/address-book' },
      { label: 'Block Explorer', href: '/explorer' },
      { label: 'Send', href: '/send' },
    ];
    expect(searchPages(entries, '')).toEqual(entries);
    expect(searchPages(entries, 'ex').map((e) => e.label)).toEqual(['Block Explorer']);
    expect(searchPages(entries, 'b').map((e) => e.label)).toEqual(['Block Explorer', 'Address Book']);
    expect(searchPages(entries, 'nd').map((e) => e.label)).toEqual(['Send']);
    expect(searchPages(entries, 'zzz')).toEqual([]);
  });

  it('splits the hosted sidechains in hosted order, with only active slots as the others', () => {
    const names = (bs: { name: string }[]) => bs.map((b) => b.name);
    expect(names(railChains([{ ...photon, downloaded: true }], '', new Set<number>()).yours)).toEqual(['photon']);
    const all = [zside, bitcoind, thunder, enforcer, bitnames, photon];
    const active = new Set([2, 9]);
    expect(names(railChains(all, '', active).yours)).toEqual(['thunder', 'zside']);
    expect(names(railChains(all, '', active).others)).toEqual(['bitnames']);
    expect(names(railChains(all, 'bitnames', active).yours)).toEqual(['thunder', 'bitnames', 'zside']);
    expect(railChains(all, 'bitnames', active).others).toEqual([]);
    expect(names(railChains(all, 'photon', active).yours)).toEqual(['thunder', 'zside', 'photon']);
    expect(names(railChains(all, '', null).others)).toEqual(['bitnames', 'photon']);
    expect(railChains(null, '', active)).toEqual({ yours: [], others: [] });
    const solana = create(BinaryStatusMsgSchema, { name: 'solana', chainLayer: 2, slot: 8, downloaded: true });
    const bbc = create(BinaryStatusMsgSchema, { name: 'bbc', chainLayer: 2, slot: 1, downloaded: true });
    expect(names(railChains([solana, bbc, photon], '', null).yours)).toEqual([]);
    expect(names(railChains([solana, bbc, photon], '', null).others)).toEqual(['photon']);
  });

});

describe('phone tab bar', () => {
  it.each([
    ['/', 'Home'],
    ['/wallet', 'Activity'],
    ['/sidechains', 'Drivechain'],
    ['/more', 'More'],
  ])('shows on %s with %s active', async (path, active) => {
    renderShell(path, true);
    const bar = await screen.findByRole('navigation', { name: 'Tabs' });
    const links = within(bar).getAllByRole('link');
    expect(links.map((l) => l.textContent)).toEqual(['Home', 'Activity', 'Drivechain', 'More']);
    expect(within(bar).getByRole('link', { current: 'page' }).textContent).toBe(active);
    expect(screen.getByRole('button', { name: 'Search' })).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Back' })).toBeNull();
    expect(screen.queryByRole('navigation', { name: 'Chains' })).toBeNull();
  });

  it('is hidden on desktop, where the side nav and the top bar stay', async () => {
    renderShell('/', false);
    const nav = await screen.findByRole('navigation', { name: 'Chains' });
    expect(tabBar()).toBeNull();
    expect(within(nav).getAllByRole('link').map((l) => l.textContent)).toContain('Activity');
    expect(screen.getByRole('button', { name: 'Settings' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Search' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Node' })).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Back' })).toBeNull();
  });

  it('shows the coin price in the top bar, left of the bell', async () => {
    renderShell('/', false);
    const pill = await screen.findByText('ECX $15.62');
    expect(pill.closest('header')).toBeTruthy();
    expect(pill.nextElementSibling?.querySelector('[aria-label="Notifications"]')).toBeTruthy();
  });

  it('opens the node panel in a column beside the page, and closes it on a second click', async () => {
    renderShell('/', false);
    const pill = await screen.findByRole('button', { name: 'Node' });
    fireEvent.click(pill);
    const column = screen.getByRole('complementary', { name: 'Node panel' });
    expect(within(column).getByRole('region', { name: 'Node' })).toBeTruthy();
    expect(column.previousElementSibling?.tagName).toBe('MAIN');
    expect(screen.getByText('page')).toBeTruthy();
    fireEvent.click(pill);
    expect(screen.queryByRole('complementary', { name: 'Node panel' })).toBeNull();
  });

  it('keeps Home and says No wallet with no picture while the node has no wallet', async () => {
    renderShell('/', false, <p>page</p>, noWalletTransport);
    expect(await screen.findByText('page')).toBeTruthy();
    const trigger = await screen.findByRole('button', { name: 'Wallets' });
    await waitFor(() => expect(trigger.textContent).toBe('No wallet'));
    expect(trigger.querySelectorAll('img, [aria-hidden="true"] svg').length).toBe(0);
  });

  it('stays on a page that is not a tab, under the chain picker, and leaves the title to the page', async () => {
    renderShell('/utxos', true);
    await screen.findByRole('navigation', { name: 'Tabs' });
    expect(screen.getByRole('button', { name: 'Chains' })).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Back' })).toBeNull();
  });

  it('shows a pushed tool page with no header and no tabs', async () => {
    renderShell('/address-book', true);
    await screen.findByText('page');
    expect(screen.queryByRole('navigation', { name: 'Tabs' })).toBeNull();
    expect(screen.queryByRole('button', { name: 'Chains' })).toBeNull();
  });
});

describe('window page', () => {
  it('covers the whole desktop window, with no side nav and no top bar', async () => {
    renderShell('/address-book', false);
    await screen.findByText('page');
    expect(screen.queryByRole('navigation', { name: 'Chains' })).toBeNull();
    expect(screen.queryByRole('button', { name: 'Node' })).toBeNull();
    expect(screen.queryByRole('button', { name: 'Search' })).toBeNull();
  });

  it('keeps the side nav beside a tool page on a desktop', async () => {
    renderShell('/censorship', false);
    expect(await screen.findByRole('navigation', { name: 'Chains' })).toBeTruthy();
  });
});

describe('side nav', () => {
  it('shows the L1 pages under L1, then Drivechain and the sidechains', async () => {
    renderShell('/', false);
    const nav = await screen.findByRole('navigation', { name: 'Chains' });
    await within(nav).findByText('Thunder');
    expect(nav.querySelector('[aria-current="true"]')?.textContent).toBe('eCash');
    expect(within(nav).getAllByRole('link').map((l) => l.textContent)).toEqual([
      'Home',
      'Activity',
      'More',
      'Drivechain',
      'Thunder',
      'ZSide',
      'BitNames',
    ]);
    expect(within(nav).getByRole('link', { current: 'page' }).textContent).toBe('Home');
  });

  it('opens the pages of a sidechain under it, and marks More for a tool', async () => {
    renderShell('/chain', false, <p>page</p>, transport, 'name=thunder');
    const nav = await screen.findByRole('navigation', { name: 'Chains' });
    await within(nav).findByText('Thunder');
    const names = within(nav).getAllByRole('link').map((l) => l.textContent);
    expect(nav.querySelector('[aria-current="true"]')?.textContent).toBe('Thunder');
    expect(names.slice(names.indexOf('ZSide') - 3, names.indexOf('ZSide'))).toEqual(['Home', 'Activity', 'More']);
    expect(within(nav).getAllByRole('link', { name: 'More' }).map((l) => l.getAttribute('href'))).toContain('/chain?name=thunder&tab=more');
    cleanup();
    renderShell('/chain', false, <p>page</p>, transport, 'name=thunder&tab=more');
    const chainNav = await screen.findByRole('navigation', { name: 'Chains' });
    await within(chainNav).findByText('Thunder');
    const current = within(chainNav).getByRole('link', { current: 'page' });
    expect([current.textContent, current.getAttribute('href')]).toEqual(['More', '/chain?name=thunder&tab=more']);
    cleanup();
    renderShell('/utxos', false);
    const tools = await screen.findByRole('navigation', { name: 'Chains' });
    expect(within(tools).getByRole('link', { current: 'page' }).textContent).toBe('More');
  });
});

describe('search', () => {
  it('opens the first page that matches on Enter', async () => {
    renderShell('/', false);
    fireEvent.click(await screen.findByRole('button', { name: 'Search' }));
    const field = screen.getByLabelText('Search pages');
    fireEvent.change(field, { target: { value: 'addr' } });
    expect(within(screen.getByRole('list', { name: 'Results' })).getAllByRole('button')[0].textContent).toBe('Address Book');
    fireEvent.submit(field.closest('form') as HTMLFormElement);
    expect(nav.push).toHaveBeenCalledWith('/address-book');
  });

  it('opens in a bottom sheet on a phone, which stays over the keyboard', async () => {
    const listeners: (() => void)[] = [];
    const viewport = { height: 844, offsetTop: 0, addEventListener: (_: string, l: () => void) => listeners.push(l), removeEventListener: () => {} };
    vi.stubGlobal('visualViewport', viewport);
    Object.defineProperty(window, 'innerHeight', { value: 844, configurable: true });
    renderShell('/', true);
    fireEvent.click(await screen.findByRole('button', { name: 'Search' }));
    const sheet = screen.getByRole('dialog', { name: 'Search' });
    expect(sheet.className).toContain('rounded-t-[20px]');
    expect(within(sheet).getByRole('button', { name: 'Close' })).toBeTruthy();
    const field = within(sheet).getByLabelText('Search pages');
    expect(document.activeElement).toBe(field);

    viewport.height = 500;
    viewport.offsetTop = 10;
    act(() => {
      for (const l of listeners) {
        l();
      }
    });
    const root = sheet.parentElement as HTMLElement;
    expect([root.style.top, root.style.height, sheet.style.maxHeight]).toEqual(['10px', '500px', '468px']);

    fireEvent.change(field, { target: { value: 'addr' } });
    fireEvent.submit(field.closest('form') as HTMLFormElement);
    expect(nav.push).toHaveBeenCalledWith('/address-book');
    vi.unstubAllGlobals();
  });
});

describe('phone chain picker', () => {
  it('shows the coin price in the header, after the chain picker and left of the bell', async () => {
    renderShell('/', true);
    const pill = await screen.findByText('ECX $15.62');
    expect(pill.closest('header')?.firstElementChild?.getAttribute('aria-label')).toBe('Chains');
    expect(pill.nextElementSibling?.querySelector('[aria-label="Notifications"]')).toBeTruthy();
  });

  it('opens a sheet with the open wallet and its chains, then New Wallet and the node', async () => {
    renderShell('/', true);
    const button = await screen.findByRole('button', { name: 'Chains' });
    expect(await within(button).findByText('wallet1')).toBeTruthy();
    fireEvent.click(button);
    const sheet = screen.getByRole('dialog', { name: 'Chains' });
    expect(await within(sheet).findByText('BitNames')).toBeTruthy();
    expect(within(sheet).getByText('wallet1')).toBeTruthy();
    expect(within(sheet).queryByRole('button', { name: /^wallet1/ })).toBeNull();
    const rows = within(sheet).getAllByRole('link');
    expect(rows.map((r) => r.getAttribute('href'))).toEqual(['/chain?name=thunder', '/chain?name=zside', '/chain?name=bitnames']);
    expect(within(sheet).queryByText('Photon')).toBeNull();
    expect(await within(sheet).findByRole('button', { name: 'New Wallet' })).toBeTruthy();
    expect(within(sheet).getByRole('button', { name: /^Node/ })).toBeTruthy();
    const selected = sheet.querySelector('[aria-current="true"]') as HTMLElement;
    for (const row of [selected, ...rows]) {
      expect(row.querySelector('.border-line')).not.toBeNull();
    }
    expect(selected.textContent).toContain('eCash');
    expect(selected.closest('a, button')).toBeNull();
    fireEvent.click(selected);
    expect(nav.push).not.toHaveBeenCalled();
    expect(screen.getByRole('dialog', { name: 'Chains' })).toBeTruthy();
    fireEvent.keyDown(document, { key: 'Escape' });
    await waitFor(() => expect(screen.queryByRole('dialog', { name: 'Chains' })).toBeNull());
  });

  it('counts maturing and pending coins in the value of each chain row, with a grey line', async () => {
    renderShell('/', true);
    fireEvent.click(await screen.findByRole('button', { name: 'Chains' }));
    const sheet = screen.getByRole('dialog', { name: 'Chains' });
    const l1 = sheet.querySelector('[aria-current="true"]') as HTMLElement;
    await waitFor(() => expect(l1.textContent).toBe('eCash1.0000,00001.0000,0000 ECX maturing'));
    const thunder = await within(sheet).findByRole('link', { name: /^Thunder/ });
    await waitFor(() => expect(thunder.textContent).toBe('Thunder0.5000,00000.5000,0000 ECX pending'));
  });

  it('shows the balance of each running sidechain row and adds it to the wallet total', async () => {
    renderShell('/', true);
    fireEvent.click(await screen.findByRole('button', { name: 'Chains' }));
    const sheet = screen.getByRole('dialog', { name: 'Chains' });
    const zside = await within(sheet).findByRole('link', { name: /^ZSide/ });
    await waitFor(() => expect(zside.textContent).toBe('ZSide0.2600,00000.0100,0000 ECX pending'));
    expect(await within(sheet).findByText('1.7600,0000 ECX')).toBeTruthy();
  });

  it('shows the same total on the All Chains card as in the sheet', async () => {
    renderShell('/', true, <AllChainsCard />);
    const card = await screen.findByRole('button', { name: /^All Chains/ });
    await waitFor(() => expect(card.textContent).toContain('1.7600,0000 ECX'));
  });

  it('offers the new wallet actions for a wallet with no encryption', async () => {
    renderShell('/', false);
    fireEvent.click(await screen.findByRole('button', { name: 'Wallets' }));
    const menu = await screen.findByRole('menu');
    await waitFor(() => expect(within(menu).getByRole('menuitem', { name: 'Encrypt Wallet' })).toBeTruthy());
    const items = within(menu).getAllByRole('menuitem').map((i) => i.textContent);
    expect(items).toEqual(
      expect.arrayContaining(['Create new wallet', 'Generate wallet', 'Paste seed phrase', 'Import descriptor']),
    );
    expect(items).not.toContain('Lock Wallet');
  });

  it('lists the other wallets, switches on a tap, and shows only L1 for a watch-only wallet', async () => {
    renderShell('/', true, <p>page</p>, walletsTransport('w1'));
    fireEvent.click(await screen.findByRole('button', { name: 'Chains' }));
    const sheet = screen.getByRole('dialog', { name: 'Chains' });
    expect(await within(sheet).findByText('Watch-only')).toBeTruthy();
    expect(await within(sheet).findByRole('link', { name: /^Thunder/ })).toBeTruthy();
    const avatars = [...sheet.querySelectorAll<HTMLElement>('span[aria-hidden="true"].rounded-full[style]')];
    expect(avatars).toHaveLength(3);
    for (const a of avatars) {
      expect(a.style.backgroundImage).toMatch(/^radial-gradient\(/);
    }
    fireEvent.click(within(sheet).getByRole('button', { name: /^Savings/ }));
    expect(await screen.findByRole('dialog', { name: 'Switch wallet' })).toBeTruthy();
    cleanup();

    renderShell('/', true, <p>page</p>, walletsTransport('w3'));
    fireEvent.click(await screen.findByRole('button', { name: 'Chains' }));
    const watch = screen.getByRole('dialog', { name: 'Chains' });
    expect(await within(watch).findByText('Savings')).toBeTruthy();
    expect(within(watch).queryByText('Thunder')).toBeNull();
    expect(within(watch).getByText('eCash')).toBeTruthy();
  });

  it('closes the sheet on a row tap and on the grabber', async () => {
    renderShell('/', true);
    fireEvent.click(await screen.findByRole('button', { name: 'Chains' }));
    fireEvent.click(await within(screen.getByRole('dialog')).findByRole('link', { name: /Thunder/ }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    fireEvent.click(screen.getByRole('button', { name: 'Chains' }));
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Close' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
  });

  it('closes the sheet on a drag down past half its height, and not on a drag in a scrolled list', async () => {
    renderShell('/', true);
    fireEvent.click(await screen.findByRole('button', { name: 'Chains' }));
    const sheet = screen.getByRole('dialog');
    Object.defineProperty(sheet, 'offsetHeight', { value: 400 });
    sheet.setPointerCapture = () => {};
    const row = await within(sheet).findByRole('link', { name: /Thunder/ });
    const list = row.closest('[data-sheet-scroll]') as HTMLElement;

    let now = 1000;
    vi.spyOn(performance, 'now').mockImplementation(() => now);
    const at = (ms: number) => {
      now += ms;
    };
    Object.defineProperty(list, 'scrollTop', { value: 50, configurable: true });
    fireEvent.pointerDown(row, { pointerType: 'mouse', button: 0, clientY: 300 });
    fireEvent.pointerMove(row, { pointerType: 'mouse', buttons: 1, clientY: 600 });
    fireEvent.pointerUp(row, { pointerType: 'mouse', clientY: 600 });
    expect(sheet.style.transform).toBe('translateY(0px)');

    Object.defineProperty(list, 'scrollTop', { value: 0, configurable: true });
    const grabber = within(sheet).getByRole('button', { name: 'Close' });
    at(400);
    fireEvent.pointerDown(grabber, { pointerType: 'mouse', button: 0, clientY: 300 });
    at(400);
    fireEvent.pointerMove(grabber, { pointerType: 'mouse', buttons: 1, clientY: 520 });
    at(50);
    fireEvent.pointerUp(grabber, { pointerType: 'mouse', clientY: 520 });
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
  });

  it('links More of a sidechain to its own More page, and marks it there', async () => {
    renderShell('/chain', true, <p>page</p>, transport, 'name=thunder&tab=more');
    const bar = await screen.findByRole('navigation', { name: 'Tabs' });
    const current = within(bar).getByRole('link', { current: 'page' });
    expect([current.textContent, current.getAttribute('href')]).toEqual(['More', '/chain?name=thunder&tab=more']);
  });

  it('keeps the same tabs on a sidechain, with that chain marked in the sheet', async () => {
    renderShell('/chain', true, <p>page</p>, transport, 'name=thunder');
    const bar = await screen.findByRole('navigation', { name: 'Tabs' });
    expect(within(bar).getAllByRole('link').map((l) => l.textContent)).toEqual(['Home', 'Activity', 'Drivechain', 'More']);
    expect(within(bar).getByRole('link', { current: 'page' }).getAttribute('href')).toBe('/chain?name=thunder');
    fireEvent.click(screen.getByRole('button', { name: 'Chains' }));
    const sheet = screen.getByRole('dialog');
    await within(sheet).findByText('ZSide');
    expect(sheet.querySelector('[aria-current="true"]')?.textContent).toContain('Thunder');
    expect(within(sheet).queryByRole('link', { name: /^Thunder/ })).toBeNull();
  });

  it('marks Activity on the Activity page of a sidechain', async () => {
    renderShell('/chain', true, <p>page</p>, transport, 'name=truthcoin&tab=activity');
    const bar = await screen.findByRole('navigation', { name: 'Tabs' });
    expect(within(bar).getByRole('link', { current: 'page' }).getAttribute('href')).toBe('/chain?name=truthcoin&tab=activity');
  });

  it('is not on desktop', async () => {
    renderShell('/', false);
    await screen.findByRole('navigation', { name: 'Chains' });
    expect(screen.queryByRole('button', { name: 'Chains' })).toBeNull();
  });
});

describe('phone breakpoint', () => {
  it('keeps the page mounted when the width crosses it', async () => {
    let phone = true;
    const listeners: (() => void)[] = [];
    vi.spyOn(window, 'matchMedia').mockImplementation(
      (query: string) =>
        ({
          get matches() {
            return phone && query === '(max-width: 639px)';
          },
          media: query,
          addEventListener: (_: string, l: () => void) => listeners.push(l),
          removeEventListener: () => {},
        }) as unknown as MediaQueryList,
    );
    let mounts = 0;
    function Page() {
      useEffect(() => {
        mounts++;
      }, []);
      return <p>page</p>;
    }
    nav.path = '/wallet';
    render(
      <RpcProvider transport={transport} bitwindowdTransport={transport}>
        <Shell>
          <Page />
        </Shell>
      </RpcProvider>,
    );
    await screen.findByText('page');
    await screen.findByRole('navigation', { name: 'Tabs' });
    phone = false;
    act(() => {
      for (const l of listeners) {
        l();
      }
    });
    await screen.findByRole('button', { name: 'Settings' });
    expect(screen.getByText('page')).toBeTruthy();
    expect(mounts).toBe(1);
  });
});

describe('More page', () => {
  it('lists the tools in groups, and opens a page or a web page', async () => {
    const open = vi.spyOn(window, 'open').mockReturnValue(null);
    renderShell('/more', true, <MorePage />);
    await within(await screen.findByRole('region', { name: 'Tools' })).findByRole('button', { name: 'Mining' });
    const groups = ['Wallet', 'Use Bitcoin', 'Tools', 'Help', 'BitWindow'];
    expect(screen.getAllByRole('heading', { level: 2 }).map((h) => h.textContent)).toEqual(groups);
    expect(within(screen.getByRole('region', { name: 'Wallet' })).getAllByRole('button').map((b) => b.textContent)).toEqual(
      moreGroups[0].items.map((i) => i.label),
    );
    fireEvent.click(screen.getByRole('button', { name: 'Address Book' }));
    expect(nav.push).toHaveBeenCalledWith('/address-book');
    fireEvent.click(screen.getByRole('button', { name: 'Starters' }));
    expect(nav.push).toHaveBeenCalledWith('/sidechains?view=starters');
    fireEvent.click(screen.getByRole('button', { name: 'Telegram' }));
    expect(open).toHaveBeenCalledWith('https://t.me/DcInsiders', '_blank', 'noopener,noreferrer');
    open.mockRestore();
  });

  it('leaves out the sidechain tools on a network with no sidechains', async () => {
    const mainnet = createRouterTransport(({ service }) => {
      service(OrchestratorService, {
        getDatadirNetwork: () => ({ selectedId: 'mainnet', selectedName: 'Bitcoin' }),
      });
      service(WalletManagerService, {
        getWalletStatus: () => ({ state: WalletState.UNLOCKED }),
      });
    });
    renderShell('/more', true, <MorePage />, mainnet);
    const tools = await screen.findByRole('region', { name: 'Tools' });
    await within(tools).findByRole('button', { name: 'Merkle Tree' });
    expect(within(tools).queryByRole('button', { name: 'Sidechain Activation' })).toBeNull();
    expect(screen.queryByRole('button', { name: 'Starters' })).toBeNull();
  });

  it('stays open while the wallet is locked, so sign out stays in reach', async () => {
    renderShell('/more', true, <MorePage />, lockedTransport);
    expect(await screen.findByRole('button', { name: 'Sign out' })).toBeTruthy();
  });

  it('lists the network pages under Tools', async () => {
    renderShell('/more', true, <MorePage />);
    const tools = await screen.findByRole('region', { name: 'Tools' });
    await within(tools).findByRole('button', { name: 'Mining' });
    expect(within(tools).getAllByRole('button').map((l) => l.textContent)).toEqual([
      'Block Explorer',
      'Console',
      'HD Wallet Explorer',
      'Hash Calculator',
      'Merkle Tree',
      'Converter',
      'Mining',
      'Mining Pools',
      'Network Statistics',
      'Debug Window',
      'View Logs',
      'Sidechain Activation',
    ]);
    fireEvent.click(within(tools).getByRole('button', { name: 'Merkle Tree' }));
    expect(nav.push).toHaveBeenCalledWith('/learn?tool=merkle-tree');
    fireEvent.click(within(tools).getByRole('button', { name: 'Sidechain Activation' }));
    expect(nav.push).toHaveBeenCalledWith('/sidechains?view=activation');
  });
});

describe('phone settings section', () => {
  it('opens the section of the query as a panel, and its close goes back to the list', async () => {
    renderShell('/settings', true, <Settings />, transport, 'section=appearance');
    const panel = await screen.findByRole('region', { name: 'Appearance' });
    fireEvent.click(within(panel).getByRole('button', { name: 'Close' }));
    expect(nav.replace).toHaveBeenCalledWith('/settings');
    expect(screen.queryByRole('region', { name: 'Appearance' })).toBeNull();
  });

  it('opens no section with no query on a phone', async () => {
    renderShell('/settings', true, <Settings />, transport);
    await screen.findByRole('navigation', { name: 'Settings sections' });
    expect(screen.queryByRole('region', { name: 'Node Mode' })).toBeNull();
  });
});
