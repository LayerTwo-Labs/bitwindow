import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { type ReactNode, useEffect } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { enforcerHeight, MorePage, menuEntries } from '@/components/more';
import { pageTitle } from '@/components/phone-shell';
import { Settings } from '@/components/settings';
import { Shell } from '@/components/shell';
import { DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import {
  BinaryStatusMsgSchema,
  GetSyncStatusResponseSchema,
  OrchestratorService,
  SidechainType,
} from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { usePhoneBack } from '@/lib/phone-back';
import { backPath, chainTabs, otherChainRow, phoneTab } from '@/lib/phone-shell';
import { RpcProvider } from '@/lib/rpc';
import { networkSwapPath } from '@/lib/settings';
import { railChains } from '@/lib/sidechains';
import { storeSession } from '@/lib/token';

const nav = vi.hoisted(() => ({ path: '/', params: '', push: vi.fn(), replace: vi.fn(), back: vi.fn() }));

vi.mock('next/navigation', () => ({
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
  });
});

const lockedTransport = createRouterTransport(({ service }) => {
  service(OrchestratorService, {
    getDatadirNetwork: () => ({ selectedId: 'signet', selectedName: 'eCash' }),
  });
  service(WalletManagerService, {
    getWalletStatus: () => ({ state: WalletState.LOCKED }),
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

describe('phone shell lib', () => {
  it('maps a path to its phone tab', () => {
    expect(phoneTab('/')).toBe('overview');
    expect(phoneTab('/wallet')).toBe('wallet');
    expect(phoneTab('/send')).toBe('wallet');
    expect(phoneTab('/checks')).toBe('wallet');
    expect(phoneTab('/console')).toBe('wallet');
    expect(phoneTab('/sidechains')).toBe('sidechains');
    expect(phoneTab('/more')).toBe('more');
    expect(phoneTab('/address-book')).toBeNull();
    expect(phoneTab('/sidechains/withdrawal-admin')).toBeNull();
    expect(phoneTab('/chain')).toBe('overview');
    expect(phoneTab('/chain', 'markets')).toBe('markets');
    expect(phoneTab('/chain', 'voting')).toBe('voting');
    expect(phoneTab('/chain', 'create')).toBe('markets');
    expect(phoneTab('/chain', 'nonsense')).toBe('overview');
    expect(phoneTab('/settings')).toBeNull();
  });

  it('sends the back button to the tab of the page', () => {
    expect(backPath('/wallet/create')).toBe('/wallet');
    expect(backPath('/address-book')).toBe('/more');
    expect(backPath('/settings/conf')).toBe('/more');
  });

  it('maps a chain to its tabs', () => {
    expect(chainTabs('').map((t) => [t.label, t.href])).toEqual([
      ['Overview', '/'],
      ['Wallet', '/wallet'],
      ['Sidechains', '/sidechains'],
      ['More', '/more'],
    ]);
    expect(chainTabs('thunder').map((t) => [t.label, t.href])).toEqual([
      ['Overview', '/chain?name=thunder'],
      ['More', '/more'],
    ]);
    expect(chainTabs('truthcoin').map((t) => [t.label, t.href])).toEqual([
      ['Overview', '/chain?name=truthcoin'],
      ['Markets', '/chain?name=truthcoin&tab=markets'],
      ['Portfolio', '/chain?name=truthcoin&tab=portfolio'],
      ['Voting', '/chain?name=truthcoin&tab=voting'],
      ['Channels', '/chain?name=truthcoin&tab=channels'],
      ['More', '/more'],
    ]);
  });

  it('splits the sidechains as the rail does, by slot, with only active slots as the others', () => {
    const names = (bs: { name: string }[]) => bs.map((b) => b.name);
    const all = [zside, bitcoind, thunder, enforcer, bitnames, photon];
    const active = new Set([2, 9]);
    expect(names(railChains(all, '', active).yours)).toEqual(['thunder', 'zside']);
    expect(names(railChains(all, '', active).others)).toEqual(['bitnames']);
    expect(names(railChains(all, 'bitnames', active).yours)).toEqual(['bitnames', 'thunder', 'zside']);
    expect(railChains(all, 'bitnames', active).others).toEqual([]);
    expect(names(railChains(all, 'photon', active).yours)).toEqual(['thunder', 'zside', 'photon']);
    expect(railChains(all, '', null).others).toEqual([]);
    expect(railChains(null, '', active)).toEqual({ yours: [], others: [] });
  });

  it('gives each page that is not a tab a title', () => {
    expect(pageTitle('/address-book')).toBe('Address Book');
    expect(pageTitle('/sidechains/withdrawal-admin')).toBe('M4 Explorer');
    expect(pageTitle('/settings/conf')).toBe('Conf Configurator');
    expect(pageTitle('/wallet/paste-seed')).toBe('Paste seed phrase');
  });
});

describe('phone tab bar', () => {
  it.each([
    ['/', 'Overview'],
    ['/wallet', 'Wallet'],
    ['/utxos', 'Wallet'],
    ['/sidechains', 'Sidechains'],
    ['/more', 'More'],
  ])('shows on %s with %s active', async (path, active) => {
    renderShell(path, true);
    const bar = await screen.findByRole('navigation', { name: 'Tabs' });
    const links = within(bar).getAllByRole('link');
    expect(links.map((l) => l.textContent)).toEqual(['Overview', 'Wallet', 'Sidechains', 'More']);
    expect(within(bar).getByRole('link', { current: 'page' }).textContent).toBe(active);
    expect(screen.queryByRole('button', { name: 'Back' })).toBeNull();
    expect(screen.queryByRole('navigation', { name: 'Chains' })).toBeNull();
  });

  it('keeps the L1 tab row on the Wallet tab only', async () => {
    renderShell('/send', true);
    await screen.findByRole('navigation', { name: 'Tabs' });
    expect(screen.getByRole('link', { name: 'Send/Receive' })).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Settings' })).toBeNull();
    expect(screen.getByRole('button', { name: 'Wallets' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Network' })).toBeTruthy();
    cleanup();
    renderShell('/', true);
    await screen.findByRole('navigation', { name: 'Tabs' });
    expect(screen.queryByRole('link', { name: 'Send/Receive' })).toBeNull();
  });

  it('is hidden on desktop, where the rail and the gear menu stay', async () => {
    renderShell('/', false);
    await screen.findByRole('navigation', { name: 'Chains' });
    expect(tabBar()).toBeNull();
    expect(screen.getByRole('button', { name: 'Settings' })).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Back' })).toBeNull();
  });

  it('is hidden on a page that is not a tab, which gets a back button and a title', async () => {
    renderShell('/address-book', true);
    await screen.findByRole('button', { name: 'Back' });
    expect(tabBar()).toBeNull();
    expect(screen.getByText('Address Book', { exact: true })).toBeTruthy();
  });
});

describe('chain sheet row', () => {
  const chain = (fields: {
    downloadable?: boolean;
    downloaded?: boolean;
    initializing?: boolean;
    running?: boolean;
    connected?: boolean;
  }) =>
    create(BinaryStatusMsgSchema, { name: 'bitnames', chainLayer: 2, slot: 2, ...fields });

  it('offers a download for a binary that is not downloaded', () => {
    expect(otherChainRow(chain({ downloadable: true }))).toEqual({ detail: 'Slot 2 · Not downloaded', action: 'download' });
    expect(otherChainRow(chain({}))).toEqual({ detail: 'Slot 2 · Not downloaded', action: null });
  });

  it('shows the live progress and no button while it downloads', () => {
    expect(otherChainRow(chain({ downloadable: true }), { mbDownloaded: 42, mbTotal: 100 })).toEqual({
      detail: 'Slot 2 · Downloading 42 %',
      action: null,
    });
  });

  it('offers a start for a downloaded binary that does not run', () => {
    expect(otherChainRow(chain({ downloaded: true }))).toEqual({ detail: 'Slot 2 · Not running', action: 'start' });
    expect(otherChainRow(chain({ downloaded: true, initializing: true })).action).toBeNull();
  });

  it('offers no button for a running binary', () => {
    expect(otherChainRow(chain({ downloaded: true, running: true })).action).toBeNull();
    expect(otherChainRow(chain({ downloaded: true, connected: true })).action).toBeNull();
  });
});

describe('chain sheet actions', () => {
  const calls: string[] = [];
  const stopped = create(BinaryStatusMsgSchema, {
    name: 'bitnames',
    displayName: 'BitNames',
    chainLayer: 2,
    slot: 2,
    downloaded: true,
  });
  const missing = create(BinaryStatusMsgSchema, {
    name: 'bitassets',
    displayName: 'BitAssets',
    chainLayer: 2,
    slot: 4,
    downloadable: true,
  });
  const actionTransport = createRouterTransport(({ service }) => {
    service(OrchestratorService, {
      getDatadirNetwork: () => ({ selectedId: 'signet', selectedName: 'eCash' }),
      async *watchBinaries() {
        yield { binaries: [bitcoind, enforcer, thunder, stopped, missing] };
        await new Promise(() => {});
      },
      downloadBinary: (req) => {
        calls.push(`download ${req.name}`);
        return {};
      },
      startBinary: (req) => {
        calls.push(`start ${req.name}${req.forceBackend ? ' backend' : ''}`);
        throw new ConnectError('bitwindowd is busy', Code.Unavailable);
      },
    });
    service(DrivechainService, {
      listSidechains: () => ({ sidechains: [{ slot: 2, title: 'BitNames' }, { slot: 4, title: 'BitAssets' }, { slot: 9, title: 'Thunder' }] }),
    });
    service(WalletManagerService, {
      getWalletStatus: () => ({ state: WalletState.UNLOCKED }),
      listWallets: () => ({ wallets: [{ id: 'w1', name: 'wallet1' }], activeWalletId: 'w1' }),
    });
  });

  it('downloads and starts a sidechain from its row, with the error in the row and the sheet open', async () => {
    calls.length = 0;
    renderShell('/', true, <p>page</p>, actionTransport);
    fireEvent.click(await screen.findByRole('button', { name: 'Chains' }));
    const sheet = screen.getByRole('dialog', { name: 'Chains' });
    expect(within(sheet).queryByRole('link', { name: /BitNames|BitAssets/ })).toBeNull();
    fireEvent.click(await within(sheet).findByRole('button', { name: 'Download BitAssets' }));
    await waitFor(() => expect(calls).toEqual(['download bitassets']));
    fireEvent.click(within(sheet).getByRole('button', { name: 'Start BitNames' }));
    expect(await within(sheet).findByText(/bitwindowd is busy/)).toBeTruthy();
    expect(calls).toEqual(['download bitassets', 'start bitnames backend']);
    expect(screen.getByRole('dialog', { name: 'Chains' })).toBeTruthy();
    expect(nav.push).not.toHaveBeenCalled();
  });
});

describe('phone chain button', () => {
  it('opens a sheet with L1 first, then your sidechains, then the others', async () => {
    renderShell('/', true);
    const button = await screen.findByRole('button', { name: 'Chains' });
    fireEvent.click(button);
    const sheet = screen.getByRole('dialog', { name: 'Chains' });
    expect(await within(sheet).findByText('BitNames')).toBeTruthy();
    const rows = within(sheet).getAllByRole('link');
    expect(rows.map((r) => r.getAttribute('href'))).toEqual(['/', '/chain?name=thunder', '/chain?name=zside']);
    expect(within(sheet).queryByText('Photon')).toBeNull();
    expect(await within(sheet).findByText('eCash')).toBeTruthy();
    expect(within(sheet).getByText('Slot 9 · Running')).toBeTruthy();
    expect(within(sheet).getByText('Slot 2 · Not downloaded')).toBeTruthy();
    expect(within(sheet).getAllByRole('heading').map((h) => h.textContent)).toEqual([
      'Chains',
      'Your sidechains',
      'Other sidechains',
    ]);
    expect(rows[0].getAttribute('aria-current')).toBe('page');
    fireEvent.keyDown(document, { key: 'Escape' });
    await waitFor(() => expect(screen.queryByRole('dialog', { name: 'Chains' })).toBeNull());
  });

  it('shows the chain logo and a caret with no status dot, and the network as an icon button', async () => {
    renderShell('/', true);
    const button = await screen.findByRole('button', { name: 'Chains' });
    expect(button.querySelectorAll('svg')).toHaveLength(2);
    expect(button.querySelector('.bg-positive')).toBeNull();
    expect(screen.getByRole('button', { name: 'Network' }).textContent).toBe('');
  });

  it('closes the sheet on a row tap and on the grabber', async () => {
    renderShell('/', true);
    fireEvent.click(await screen.findByRole('button', { name: 'Chains' }));
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('link', { name: /Thunder/ }));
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
    const row = within(sheet).getByRole('link', { name: /Thunder/ });
    const list = row.parentElement as HTMLElement;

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
    fireEvent.pointerDown(grabber, { pointerType: 'mouse', button: 0, clientY: 300 });
    at(400);
    fireEvent.pointerMove(grabber, { pointerType: 'mouse', buttons: 1, clientY: 340 });
    expect(sheet.style.transform).toBe('translateY(40px)');
    at(50);
    fireEvent.pointerUp(grabber, { pointerType: 'mouse', clientY: 340 });
    expect(screen.getByRole('dialog').style.transform).toBe('translateY(0px)');

    fireEvent.pointerDown(grabber, { pointerType: 'mouse', button: 0, clientY: 300 });
    fireEvent.pointerMove(grabber, { pointerType: 'mouse', buttons: 1, clientY: 250 });
    fireEvent.pointerMove(grabber, { pointerType: 'mouse', buttons: 0, clientY: 450 });
    fireEvent.pointerMove(grabber, { pointerType: 'mouse', buttons: 0, clientY: 500 });
    expect(sheet.style.transform).toBe('translateY(0px)');

    at(400);
    fireEvent.pointerDown(grabber, { pointerType: 'mouse', button: 0, clientY: 300 });
    at(400);
    fireEvent.pointerMove(grabber, { pointerType: 'mouse', buttons: 1, clientY: 520 });
    at(50);
    fireEvent.pointerUp(grabber, { pointerType: 'mouse', clientY: 520 });
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
  });

  it('shows the tabs of the open sidechain, with that chain marked in the sheet', async () => {
    renderShell('/chain', true, <p>page</p>, transport, 'name=thunder');
    const bar = await screen.findByRole('navigation', { name: 'Tabs' });
    expect(within(bar).getAllByRole('link').map((l) => l.textContent)).toEqual(['Overview', 'More']);
    expect(within(bar).getByRole('link', { current: 'page' }).getAttribute('href')).toBe('/chain?name=thunder');
    expect(screen.queryByRole('button', { name: 'Back' })).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Chains' }));
    const open = within(screen.getByRole('dialog')).getByRole('link', { current: 'page' });
    expect(open.getAttribute('href')).toBe('/chain?name=thunder');
  });

  it('is not on desktop', async () => {
    renderShell('/', false);
    await screen.findByRole('navigation', { name: 'Chains' });
    expect(screen.queryByRole('button', { name: 'Chains' })).toBeNull();
  });
});

describe('phone back button', () => {
  it('opens the tab of the page when no entry is before it', async () => {
    renderShell('/address-book', true);
    fireEvent.click(await screen.findByRole('button', { name: 'Back' }));
    expect(nav.replace).toHaveBeenCalledWith('/more');
    expect(nav.back).not.toHaveBeenCalled();
  });

  it('goes back in history after an in-app move', async () => {
    const view = renderShell('/more', true);
    await screen.findByRole('navigation', { name: 'Tabs' });
    nav.path = '/address-book';
    view.rerender(
      <RpcProvider transport={transport} bitwindowdTransport={transport}>
        <Shell>
          <p>page</p>
        </Shell>
      </RpcProvider>,
    );
    fireEvent.click(await screen.findByRole('button', { name: 'Back' }));
    expect(nav.back).toHaveBeenCalled();
    expect(nav.replace).not.toHaveBeenCalled();
  });

  it('shows the title of a page part with no back action and goes back in history', async () => {
    function Editor() {
      usePhoneBack(true, 'Edit bitcoin.conf', null);
      return <p>editor</p>;
    }
    const page = (child: ReactNode) => (
      <RpcProvider transport={transport} bitwindowdTransport={transport}>
        <Shell>{child}</Shell>
      </RpcProvider>
    );
    const view = renderShell('/settings', true);
    await screen.findByRole('button', { name: 'Back' });
    nav.path = '/conf';
    view.rerender(page(<Editor />));
    const back = await screen.findByRole('button', { name: 'Back' });
    expect(within(back.parentElement as HTMLElement).getByText('Edit bitcoin.conf')).toBeTruthy();
    fireEvent.click(back);
    expect(nav.back).toHaveBeenCalled();
    expect(nav.push).not.toHaveBeenCalled();
    expect(nav.replace).not.toHaveBeenCalled();
  });

  it('counts a browser back as one step less', async () => {
    const page = () => (
      <RpcProvider transport={transport} bitwindowdTransport={transport}>
        <Shell>
          <p>page</p>
        </Shell>
      </RpcProvider>
    );
    const view = renderShell('/address-book', true);
    await screen.findByRole('button', { name: 'Back' });
    nav.path = '/deniability';
    view.rerender(page());
    await screen.findByText('Deniability', { exact: true });
    act(() => {
      window.dispatchEvent(new PopStateEvent('popstate'));
    });
    nav.path = '/address-book';
    view.rerender(page());
    await screen.findByText('Address Book', { exact: true });
    fireEvent.click(screen.getByRole('button', { name: 'Back' }));
    expect(nav.replace).toHaveBeenCalledWith('/more');
    expect(nav.back).not.toHaveBeenCalled();
  });

  it('counts a browser forward as one step more', async () => {
    const page = () => (
      <RpcProvider transport={transport} bitwindowdTransport={transport}>
        <Shell>
          <p>page</p>
        </Shell>
      </RpcProvider>
    );
    const view = renderShell('/', true);
    await screen.findByRole('navigation', { name: 'Tabs' });
    for (const [path, pop] of [
      ['/settings', false],
      ['/', true],
      ['/settings', true],
    ] as const) {
      if (pop) {
        act(() => {
          window.dispatchEvent(new PopStateEvent('popstate'));
        });
      }
      nav.path = path;
      view.rerender(page());
    }
    fireEvent.click(await screen.findByRole('button', { name: 'Back' }));
    expect(nav.back).toHaveBeenCalled();
    expect(nav.replace).not.toHaveBeenCalled();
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
    nav.path = '/send';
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
  it('lists every menu item and the network facts', async () => {
    renderShell('/more', true, <MorePage />);
    const network = await screen.findByRole('region', { name: 'Network' });
    expect(await within(network).findByText('eCash')).toBeTruthy();
    expect(await within(network).findByText('48213')).toBeTruthy();
    expect(within(network).getByText('13 blocks behind')).toBeTruthy();
    expect(within(network).getAllByText(/48213/)).toHaveLength(1);
    expect(await within(network).findByText('Thunder blocks')).toBeTruthy();
    expect(within(network).getByText('9870')).toBeTruthy();
    const rows = ['Wallet', 'Tools', 'BitWindow'].flatMap((g) =>
      Array.from(screen.getByRole('region', { name: g }).querySelectorAll('a, button'), (r) => r.textContent),
    );
    expect(rows.sort()).toEqual(menuEntries.map((e) => e.label).sort());
    expect(within(screen.getByRole('region', { name: 'Wallet' })).getAllByRole('link').map((l) => l.textContent)).toEqual([
      'Address Book',
      'Deniability',
      'Multisig Lounge',
      'Transaction Censorship',
      'Write a Check',
      'Consolidate',
      'PSBT Signer',
      'M4 Explorer',
      'Timestamp File(s)',
      'HD Wallet Explorer',
    ]);
    expect(screen.getByRole('link', { name: 'Telegram' }).getAttribute('target')).toBe('_blank');
    expect(screen.getByRole('link', { name: 'Address Book' }).getAttribute('href')).toBe('/address-book');
  });

  it('opens the network sheet from the network row and starts the switch from it', async () => {
    renderShell('/more', true, <MorePage />);
    fireEvent.click(await screen.findByRole('button', { name: /^Network/ }));
    const sheet = await screen.findByRole('dialog', { name: 'Network' });
    const current = await within(sheet).findByRole('button', { name: 'Regtest' });
    expect(current.getAttribute('aria-current')).toBe('true');
    fireEvent.click(current);
    await waitFor(() => expect(screen.queryByRole('dialog', { name: 'Network' })).toBeNull());
    expect(nav.push).not.toHaveBeenCalled();

    fireEvent.click(screen.getByRole('button', { name: /^Network/ }));
    fireEvent.click(await within(await screen.findByRole('dialog', { name: 'Network' })).findByRole('button', { name: 'Signet' }));
    expect(nav.push).toHaveBeenCalledWith(networkSwapPath('signet'));
    await waitFor(() => expect(screen.queryByRole('dialog', { name: 'Network' })).toBeNull());
  });

  it('shows the enforcer height as a difference to the L1 blocks', () => {
    const l1 = { blocks: 4083, headers: 4083, error: '' };
    expect(enforcerHeight(undefined, l1)).toBe('…');
    expect(enforcerHeight({ blocks: 4083, headers: 4083, error: '' }, l1)).toBe('Synced');
    expect(enforcerHeight({ blocks: 4082, headers: 4083, error: '' }, l1)).toBe('1 block behind');
    expect(enforcerHeight({ blocks: 4017, headers: 4083, error: '' }, l1)).toBe('66 blocks behind');
    expect(enforcerHeight({ blocks: 4017, headers: 4083, error: '' }, undefined)).toBe('4017');
    expect(enforcerHeight({ blocks: 4017, headers: 4083, error: '' }, { ...l1, error: 'no core' })).toBe('4017');
    expect(enforcerHeight({ blocks: 0, headers: 0, error: 'not connected' }, l1)).toBe('not connected');
  });

  it('stays open while the wallet is locked, so sign out stays in reach', async () => {
    renderShell('/more', true, <MorePage />, lockedTransport);
    expect(await screen.findByRole('button', { name: 'Sign out' })).toBeTruthy();
  });

  it('shares its list with the gear menu, less the external link', async () => {
    renderShell('/', false);
    fireEvent.click(await screen.findByRole('button', { name: 'Settings' }));
    const items = screen.getAllByRole('menuitem').map((i) => i.textContent);
    expect(items).toEqual(menuEntries.filter((e) => !e.external).map((e) => e.label));
    fireEvent.click(screen.getByRole('menuitem', { name: 'HD Wallet Explorer' }));
    expect(nav.push).toHaveBeenCalledWith('/hd-wallet');
  });
});

describe('phone status bar', () => {
  it('shows no balance on the wallet home, where the page shows it', async () => {
    renderShell('/overview', true);
    expect(await within(screen.getByRole('contentinfo')).findByText(/Balance unavailable|…|ECX/)).toBeTruthy();
    cleanup();
    renderShell('/wallet', true);
    await screen.findByRole('contentinfo');
    expect(within(screen.getByRole('contentinfo')).queryByText(/Balance unavailable|ECX/)).toBeNull();
  });
});

describe('phone settings section', () => {
  it('shows one back button and the section name as the only title', async () => {
    renderShell('/settings', true, <Settings />, transport, 'section=appearance');
    const header = (await screen.findByRole('button', { name: 'Back' })).parentElement as HTMLElement;
    expect(await within(header).findByText('Appearance')).toBeTruthy();
    expect(screen.getAllByRole('button', { name: 'Back' })).toHaveLength(1);
    expect(screen.getAllByText('Appearance')).toHaveLength(1);
    fireEvent.click(screen.getByRole('button', { name: 'Back' }));
    expect(nav.replace).toHaveBeenCalledWith('/settings');
  });

  it('gives the back bar back to the page when the section closes', async () => {
    const view = renderShell('/settings', true, <Settings />, transport, 'section=appearance');
    await screen.findByText('Appearance');
    view.unmount();
    renderShell('/settings', true, <Settings />, transport);
    const header = (await screen.findByRole('button', { name: 'Back' })).parentElement as HTMLElement;
    expect(within(header).queryByText('Appearance')).toBeNull();
  });
});
