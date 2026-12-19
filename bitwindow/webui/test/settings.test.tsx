import { Code, ConnectError, createRouterTransport, type Transport } from '@connectrpc/connect';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Settings } from '@/components/settings';
import { RemoteEnforcerDialog } from '@/components/settings-soft-forks';
import { walletPasswordHeader } from '@/components/wallet-password';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { BinaryType, DeletionType, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { NodeMode, WalletManagerService, WalletState, WalletType } from '@/gen/walletmanager/v1/walletmanager_pb';
import { appearanceKey } from '@/lib/appearance';
import { RpcProvider } from '@/lib/rpc';

const nav = vi.hoisted(() => ({ section: 'node-mode', replace: (_: string) => {} }));

vi.mock('next/navigation', () => ({
  useRouter: () => ({ replace: (path: string) => nav.replace(path), push: vi.fn() }),
  usePathname: () => '/settings',
  useSearchParams: () => new URLSearchParams(nav.section ? `section=${nav.section}` : ''),
}));

beforeEach(() => {
  nav.section = 'node-mode';
  nav.replace = () => {};
});

afterEach(() => {
  cleanup();
  window.localStorage.clear();
});

type Call = { method: string; body: unknown; header: string | null };

const password = 'pass';

/** Records each call, and rejects a wrong password like the web gate. */
function gate(calls: Call[]) {
  return <T,>(method: string, body: unknown, header: string | null, result: T): T => {
    calls.push({ method, body, header });
    if (header !== null && header !== btoa(password)) {
      throw new ConnectError('wrong wallet password', Code.PermissionDenied);
    }
    return result;
  };
}

type Options = {
  mode?: NodeMode;
  remote?: boolean;
  walletType?: WalletType;
  privateConf?: boolean;
  network?: string;
  deleteGate?: Promise<void>;
  dataDir?: string;
  picture?: boolean;
};

function setup(ui: ReactNode, o: Options = {}) {
  const calls: Call[] = [];
  const check = gate(calls);
  const h = (ctx: { requestHeader: Headers }) => ctx.requestHeader.get(walletPasswordHeader);
  let mode = o.mode ?? NodeMode.FULL;
  let paranoid = false;
  let dataDir = o.dataDir ?? '';
  const wallets = [
    {
      id: 'w1',
      name: 'Main',
      walletType: o.walletType ?? WalletType.ENFORCER,
      isStarter: true,
      gradientJson: o.picture ? '{"picture_path":"/bw/wallet_pictures/w1-1.png"}' : '',
    },
  ];
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      getNodeMode: () => ({ mode, remoteEnforcerAvailable: o.remote ?? false, lightModeAvailable: true }),
      setNodeMode: (req, ctx) => {
        check('setNodeMode', { mode: req.mode }, h(ctx), {});
        mode = req.mode;
        return {};
      },
      listWallets: () => ({ wallets, activeWalletId: 'w1' }),
      getWalletStatus: () => ({ state: WalletState.UNLOCKED, encrypted: true }),
      getRemoteEnforcer: () => ({ url: 'https://default:1', isOverride: false }),
      setRemoteEnforcer: (req, ctx) => check('setRemoteEnforcer', { url: req.url }, h(ctx), {}),
      updateWalletMetadata: (req, ctx) =>
        check(
          'updateWalletMetadata',
          { id: req.walletId, name: req.name, ...(req.removePicture ? { removePicture: true } : {}) },
          h(ctx),
          {},
        ),
      getWalletPicture: (req) => {
        calls.push({ method: 'getWalletPicture', body: { id: req.walletId }, header: null });
        return { png: new Uint8Array([137, 80, 78, 71]) };
      },
      getBalance: () => ({ confirmedSats: 100000000, unconfirmedSats: 0, immatureSats: 0 }),
      deleteWallet: (req, ctx) => check('deleteWallet', { id: req.walletId }, h(ctx), {}),
      listCoreVariants: () => ({ variants: [] }),
    });
    service(BitcoinConfService, {
      getBitcoinConfig: (_, ctx) =>
        check('getBitcoinConfig', {}, h(ctx), {
          network: o.network ?? 'regtest',
          hasPrivateConf: o.privateConf ?? false,
          defaultDatadir: '/data',
        }),
      getBitcoinNetworkInfo: (_, ctx) =>
        check('getBitcoinNetworkInfo', {}, h(ctx), { network: o.network ?? 'regtest', hasPrivateConf: o.privateConf ?? false }),
      prepareNetworkChange: (req, ctx) => check('prepareNetworkChange', { network: req.network }, h(ctx), {}),
      getBitcoinDataDir: () => ({
        network: o.network ?? 'regtest',
        dataDir,
        pickedDir: dataDir.replace(/\/ecash$/, ''),
        hasPrivateConf: o.privateConf ?? false,
      }),
      setBitcoinConfigDataDir: (req, ctx) => {
        check('setBitcoinConfigDataDir', { dataDir: req.dataDir, network: req.network }, h(ctx), {});
        dataDir = req.dataDir;
        return {};
      },
      listNetworks: () => ({
        networks: [
          { id: 'regtest', network: 'regtest', displayName: 'Regtest', isCurrent: true },
          { id: 'signet', network: 'signet', displayName: 'Signet', isCurrent: false },
        ],
      }),
    });
    service(OrchestratorService, {
      getParanoidMode: () => ({ enabled: paranoid }),
      setParanoidMode: (req, ctx) => {
        check('setParanoidMode', { enabled: req.enabled }, h(ctx), {});
        paranoid = req.enabled;
        return {};
      },
      restartL1: (_, ctx) => check('restartL1', {}, h(ctx), {}),
      startWithL1: (req, ctx) => check('startWithL1', { target: req.target }, h(ctx), {}),
      getDatadirNetwork: () => ({}),
      getSnapshotStatus: () => ({}),
      gatherFilesToDelete: (req, ctx) =>
        check('gatherFilesToDelete', { binaries: req.items.map((i) => i.binary) }, h(ctx), {
          files: [
            { path: '/node/regtest', deletionType: DeletionType.DATA },
            { path: '/node/wallet.db', deletionType: DeletionType.WALLET },
          ],
        }),
      async *deleteFiles(req, ctx) {
        check('deleteFiles', { count: req.items.length }, h(ctx), {});
        await o.deleteGate;
        yield { path: '/node/regtest', error: '' };
        yield { path: '/node/wallet.db', error: '' };
      },
    });
  });
  const bitwindowd = createRouterTransport(({ service }) => {
    service(BitwindowdService, {
      updateNetwork: (req, ctx) => check('updateNetwork', { network: req.network, networkId: req.networkId }, h(ctx), {}),
    });
    service(WalletService, {
      createBackup: (_, ctx) => check('createBackup', {}, h(ctx), { backupData: new Uint8Array([1, 2]) }),
    });
  });
  render(
    <RpcProvider transport={transport as Transport} bitwindowdTransport={bitwindowd as Transport}>
      {ui}
    </RpcProvider>,
  );
  return calls;
}

const type = (label: string, value: string) => fireEvent.change(screen.getByLabelText(label), { target: { value } });
const press = (name: string) => fireEvent.click(screen.getByRole('button', { name }));
const signed = (calls: Call[], method: string) => calls.filter((c) => c.method === method);

describe('Settings', () => {
  it('shows the section of the query and changes it from the side nav', async () => {
    const replaced: string[] = [];
    nav.replace = (path) => replaced.push(path);
    setup(<Settings />);
    expect(screen.getByRole('heading', { name: 'Settings' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Node mode' }).getAttribute('aria-current')).toBe('page');
    expect(screen.getAllByRole('button').map((b) => b.textContent)).toEqual(
      expect.arrayContaining(['Appearance', 'Advanced', 'Reset']),
    );
    press('Reset');
    expect(replaced).toEqual(['/settings?section=reset']);
  });
});

describe('Node mode', () => {
  it('switches to light mode with the password and starts the remote enforcer', async () => {
    const calls = setup(<Settings />, { remote: true, walletType: WalletType.ELECTRUM });
    const toggle = await screen.findByRole('switch', { name: 'Full mode' });
    await waitFor(() => expect(toggle.getAttribute('aria-checked')).toBe('true'));
    fireEvent.click(toggle);
    const dialog = screen.getByRole('dialog', { name: 'Switch to light mode' });
    expect(dialog.textContent).toContain('No wallet and no key is deleted.');
    type('Wallet password', 'nope');
    press('Switch');
    expect(await screen.findByText('Incorrect password')).toBeTruthy();
    type('Wallet password', password);
    press('Switch');
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(signed(calls, 'setNodeMode').map((c) => [c.body, c.header])).toEqual([
      [{ mode: NodeMode.LIGHT }, btoa('nope')],
      [{ mode: NodeMode.LIGHT }, btoa(password)],
    ]);
    expect(signed(calls, 'startWithL1')).toEqual([{ method: 'startWithL1', body: { target: 'enforcer' }, header: btoa(password) }]);
    await waitFor(() => expect(screen.getByRole('switch', { name: 'Full mode' }).getAttribute('aria-checked')).toBe('false'));
  });

  it('keeps full mode while the active wallet needs Bitcoin Core', async () => {
    setup(<Settings />);
    const toggle = await screen.findByRole('switch', { name: 'Full mode' });
    await waitFor(() => expect(toggle.getAttribute('aria-checked')).toBe('true'));
    fireEvent.click(toggle);
    expect(await screen.findByText(/Switch to an electrum wallet first/)).toBeTruthy();
    expect(screen.queryByRole('dialog')).toBeNull();
  });
});

describe('Network', () => {
  const pick = async () => {
    nav.section = 'network';
    const select = (await screen.findByRole('combobox', { name: 'Network' })) as HTMLSelectElement;
    fireEvent.change(select, { target: { value: 'signet' } });
  };

  it('swaps the network through bitwindowd after a wrong password', async () => {
    nav.section = 'network';
    const calls = setup(<Settings />);
    await pick();
    expect(await screen.findByText('Switch Bitcoin Network')).toBeTruthy();
    type('Wallet password', 'nope');
    press('Switch to Signet');
    expect(await screen.findByText('Incorrect password')).toBeTruthy();
    type('Wallet password', password);
    press('Switch to Signet');
    expect(await screen.findByText('Network Switch Complete')).toBeTruthy();
    expect(screen.getByText('Switched from Regtest to Signet.')).toBeTruthy();
    expect(signed(calls, 'updateNetwork')).toEqual([
      { method: 'updateNetwork', body: { network: 'signet', networkId: 'signet' }, header: btoa(password) },
    ]);
    expect(signed(calls, 'getBitcoinConfig')).toEqual([]);
    expect(signed(calls, 'getBitcoinNetworkInfo').every((c) => c.header === null)).toBe(true);
  });

  it('stops at a private bitcoin.conf', async () => {
    nav.section = 'network';
    const calls = setup(<Settings />, { privateConf: true });
    await pick();
    type('Wallet password', password);
    press('Switch to Signet');
    expect(await screen.findByText(/Network is controlled by your bitcoin.conf file/)).toBeTruthy();
    expect(signed(calls, 'prepareNetworkChange')).toEqual([]);
    expect(signed(calls, 'updateNetwork')).toEqual([]);
    expect(signed(calls, 'getBitcoinNetworkInfo')).toEqual([{ method: 'getBitcoinNetworkInfo', body: {}, header: null }]);
  });
});

describe('Data directory', () => {
  it('hides the row on regtest with no data directory', async () => {
    nav.section = 'network';
    setup(<Settings />);
    await screen.findByRole('combobox', { name: 'Network' });
    await waitFor(() => expect(screen.queryByText('Data directory')).toBeNull());
  });

  it('shows the default directory on mainnet', async () => {
    nav.section = 'network';
    setup(<Settings />, { network: 'mainnet' });
    const path = (await screen.findByRole('textbox', { name: 'Data directory path' })) as HTMLInputElement;
    expect(path.value).toBe('Default directory');
    expect(screen.queryByRole('button', { name: 'Data directory actions' })).toBeNull();
  });

  it('changes the directory with the password, then restarts Bitcoin Core', async () => {
    nav.section = 'network';
    const calls = setup(<Settings />, { dataDir: '/old' });
    const path = (await screen.findByRole('textbox', { name: 'Data directory path' })) as HTMLInputElement;
    expect(path.value).toBe('/old');
    expect(screen.getByText('Where Bitcoin Core writes chain data (2.5TB+ on mainnet)')).toBeTruthy();
    press('Change');
    type('Data directory', '/new');
    type('Wallet password', 'nope');
    press('Save');
    expect(await screen.findByText('Incorrect password')).toBeTruthy();
    type('Wallet password', password);
    press('Save');
    expect(await screen.findByText('Apply Changes')).toBeTruthy();
    expect(screen.getByText(/Bitcoin Core needs to restart for the new data directory/)).toBeTruthy();
    type('Wallet password', password);
    press('Restart Now');
    expect(await screen.findByText('Restart Complete')).toBeTruthy();
    expect(signed(calls, 'setBitcoinConfigDataDir').map((c) => [c.body, c.header])).toEqual([
      [{ dataDir: '/new', network: 'regtest' }, btoa('nope')],
      [{ dataDir: '/new', network: 'regtest' }, btoa(password)],
    ]);
    expect(signed(calls, 'restartL1')).toEqual([{ method: 'restartL1', body: {}, header: btoa(password) }]);
  });

  it('starts from the picked eCash folder and saves nothing when it stays the same', async () => {
    nav.section = 'network';
    const calls = setup(<Settings />, { network: 'ecash', dataDir: '/data/ecash' });
    const path = (await screen.findByRole('textbox', { name: 'Data directory path' })) as HTMLInputElement;
    expect(path.value).toBe('/data/ecash');
    press('Change');
    expect((screen.getByLabelText('Data directory', { selector: 'input' }) as HTMLInputElement).value).toBe('/data');
    type('Wallet password', password);
    press('Save');
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(signed(calls, 'setBitcoinConfigDataDir')).toEqual([]);
    expect(screen.queryByText('Apply Changes')).toBeNull();
  });

  it('clears the directory with the password and no restart', async () => {
    nav.section = 'network';
    const calls = setup(<Settings />, { network: 'mainnet', dataDir: '/old' });
    fireEvent.click(await screen.findByRole('button', { name: 'Data directory actions' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Clear' }));
    type('Wallet password', password);
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Clear' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(signed(calls, 'setBitcoinConfigDataDir')).toEqual([
      { method: 'setBitcoinConfigDataDir', body: { dataDir: '', network: 'mainnet' }, header: btoa(password) },
    ]);
    expect(signed(calls, 'restartL1')).toEqual([]);
    const path = (await screen.findByRole('textbox', { name: 'Data directory path' })) as HTMLInputElement;
    await waitFor(() => expect(path.value).toBe('Default directory'));
  });

  it('shows a private bitcoin.conf with no Change button', async () => {
    nav.section = 'network';
    setup(<Settings />, { network: 'mainnet', dataDir: '/mine', privateConf: true });
    expect(await screen.findByText('Your own bitcoin.conf file controls the data directory')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Change' })).toBeNull();
  });
});

describe('Advanced', () => {
  it('turns paranoid mode on with the password', async () => {
    nav.section = 'advanced';
    const calls = setup(<Settings />);
    const toggle = await screen.findByRole('switch', { name: 'Paranoid mode' });
    await waitFor(() => expect((toggle as HTMLButtonElement).disabled).toBe(false));
    expect(toggle.getAttribute('aria-checked')).toBe('false');
    expect(screen.getByText(/Lock chains_config.json/)).toBeTruthy();
    fireEvent.click(toggle);
    type('Wallet password', 'nope');
    press('Turn on');
    expect(await screen.findByText('Incorrect password')).toBeTruthy();
    type('Wallet password', password);
    press('Turn on');
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    await waitFor(() => expect(screen.getByRole('switch', { name: 'Paranoid mode' }).getAttribute('aria-checked')).toBe('true'));
    expect(signed(calls, 'setParanoidMode').map((c) => [c.body, c.header])).toEqual([
      [{ enabled: true }, btoa('nope')],
      [{ enabled: true }, btoa(password)],
    ]);
  });
});

describe('RemoteEnforcerDialog', () => {
  it('shows the endpoint and saves a new URL with the password', async () => {
    const onClose = vi.fn();
    const calls = setup(<RemoteEnforcerDialog onClose={onClose} />);
    expect(await screen.findByText('https://default:1')).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Use default' }) as HTMLButtonElement).disabled).toBe(true);
    type('New URL', 'https://mine:2');
    type('Wallet password', password);
    press('Save');
    await waitFor(() => expect(onClose).toHaveBeenCalled());
    expect(signed(calls, 'setRemoteEnforcer')).toEqual([
      { method: 'setRemoteEnforcer', body: { url: 'https://mine:2' }, header: btoa(password) },
    ]);
  });
});

describe('Wallet', () => {
  it('renames a wallet with the password', async () => {
    nav.section = 'wallet';
    const calls = setup(<Settings />);
    fireEvent.click(await screen.findByRole('button', { name: 'Edit Main' }));
    const dialog = screen.getByRole('dialog', { name: 'Edit wallet' });
    expect((within(dialog).getByRole('button', { name: 'Delete wallet' }) as HTMLButtonElement).disabled).toBe(false);
    type('Wallet name', 'Savings');
    type('Wallet password', password);
    press('Save');
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(signed(calls, 'updateWalletMetadata')).toEqual([
      { method: 'updateWalletMetadata', body: { id: 'w1', name: 'Savings' }, header: btoa(password) },
    ]);
  });

  it('shows the saved picture and removes it with the password', async () => {
    nav.section = 'wallet';
    const calls = setup(<Settings />, { picture: true });
    fireEvent.click(await screen.findByRole('button', { name: 'Edit Main' }));
    const dialog = screen.getByRole('dialog', { name: 'Edit wallet' });
    expect(within(dialog).getByText('Set your own picture avatar to remember this wallet by.')).toBeTruthy();
    await waitFor(() => expect(signed(calls, 'getWalletPicture')).not.toHaveLength(0));
    await waitFor(() => expect(dialog.innerHTML).toContain('data:image/png;base64,iVBORw=='));
    fireEvent.click(within(dialog).getByRole('button', { name: 'Remove' }));
    expect(within(dialog).queryByRole('button', { name: 'Remove' })).toBeNull();
    expect(dialog.innerHTML).not.toContain('data:image/png');
    type('Wallet password', password);
    press('Save');
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(signed(calls, 'updateWalletMetadata')).toEqual([
      { method: 'updateWalletMetadata', body: { id: 'w1', name: 'Main', removePicture: true }, header: btoa(password) },
    ]);
  });

  it('reads no picture for a wallet with none', async () => {
    nav.section = 'wallet';
    const calls = setup(<Settings />);
    fireEvent.click(await screen.findByRole('button', { name: 'Edit Main' }));
    expect(within(screen.getByRole('dialog')).queryByRole('button', { name: 'Remove' })).toBeNull();
    expect(signed(calls, 'getWalletPicture')).toEqual([]);
  });

  it('names the balance before a delete', async () => {
    nav.section = 'wallet';
    const calls = setup(<Settings />);
    fireEvent.click(await screen.findByRole('button', { name: 'Edit Main' }));
    press('Delete wallet');
    const dialog = screen.getByRole('dialog', { name: 'Delete Main?' });
    await waitFor(() => expect(dialog.textContent).toContain('Main holds'));
    type('Wallet password', password);
    fireEvent.click(within(dialog).getByRole('button', { name: 'Delete wallet' }));
    await waitFor(() => expect(signed(calls, 'deleteWallet')).toHaveLength(1));
    expect(signed(calls, 'deleteWallet')[0].header).toBe(btoa(password));
  });

  it('downloads a backup', async () => {
    nav.section = 'wallet';
    const created = vi.fn(() => 'blob:x');
    URL.createObjectURL = created;
    URL.revokeObjectURL = vi.fn();
    const calls = setup(<Settings />);
    fireEvent.click(await screen.findByRole('button', { name: 'Back up' }));
    expect(screen.getByText('Backup your wallet')).toBeTruthy();
    type('Wallet password', password);
    press('Create Backup');
    expect(await screen.findByText('Backup complete!')).toBeTruthy();
    expect(created).toHaveBeenCalled();
    expect(signed(calls, 'createBackup')[0].header).toBe(btoa(password));
  });
});

describe('Appearance', () => {
  it('cycles the theme and stores the font', async () => {
    nav.section = 'appearance';
    setup(<Settings />);
    press('System theme');
    expect(JSON.parse(window.localStorage.getItem(appearanceKey) ?? '{}')).toEqual({ theme: 'dark', font: 'sans' });
    expect(screen.getByRole('button', { name: 'Dark theme' })).toBeTruthy();
    fireEvent.change(screen.getByRole('combobox', { name: 'Font' }), { target: { value: 'mono' } });
    expect(document.documentElement.dataset.font).toBe('mono');
  });
});

describe('Reset', () => {
  it('lists the files with no password, then deletes them with the password', async () => {
    nav.section = 'reset';
    let release = () => {};
    const gate = new Promise<void>((resolve) => {
      release = resolve;
    });
    const calls = setup(<Settings />, { deleteGate: gate });
    expect((screen.getByRole('button', { name: 'Reset Selected' }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.click(screen.getByRole('checkbox', { name: 'Blockchain data' }));
    fireEvent.click(screen.getByRole('checkbox', { name: 'BitWindow settings' }));
    press('Reset Selected');
    expect(await screen.findByText('/node/regtest')).toBeTruthy();
    expect(screen.getByText('The following 2 items will be deleted or moved:')).toBeTruthy();
    expect(signed(calls, 'gatherFilesToDelete')).toEqual([
      {
        method: 'gatherFilesToDelete',
        body: { binaries: [BinaryType.BITCOIND, BinaryType.ENFORCER, BinaryType.BITWINDOWD, BinaryType.DRIVECHAIND] },
        header: null,
      },
    ]);
    type('Wallet password', 'nope');
    press('Reset 2 items');
    expect(await screen.findByText('Incorrect password')).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Cancel' }) as HTMLButtonElement).disabled).toBe(false);
    type('Wallet password', password);
    await act(async () => press('Reset 2 items'));
    expect((screen.getByRole('button', { name: 'Cancel' }) as HTMLButtonElement).disabled).toBe(true);
    expect((screen.getByRole('button', { name: 'Back' }) as HTMLButtonElement).disabled).toBe(true);
    expect(screen.getByText('Stopping binaries...')).toBeTruthy();
    release();
    expect(await screen.findByText('Reset Complete')).toBeTruthy();
    expect(screen.getByText('Reset 2 items')).toBeTruthy();
    expect(signed(calls, 'deleteFiles').map((c) => c.header)).toEqual([btoa('nope'), btoa(password)]);
  });
});
