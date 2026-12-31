import { Code, ConnectError, createRouterTransport, type Transport } from '@connectrpc/connect';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Settings } from '@/components/settings';
import { RemoteEnforcerDialog } from '@/components/settings-soft-forks';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { BinaryType, DeletionType, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { NodeMode, WalletManagerService, WalletState, WalletType } from '@/gen/walletmanager/v1/walletmanager_pb';
import { appearanceKey } from '@/lib/appearance';
import { RpcProvider } from '@/lib/rpc';
import { unitKey } from '@/lib/unit';

const nav = vi.hoisted(() => ({ section: 'node-mode', extra: '', replace: (_: string) => {}, back: () => {}, depth: 0 }));

vi.mock('@/lib/history-depth', () => ({ historyDepth: () => nav.depth }));

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ replace: (path: string) => nav.replace(path), push: vi.fn(), back: () => nav.back() }),
  usePathname: () => '/settings',
  useSearchParams: () => new URLSearchParams(`${nav.section ? `section=${nav.section}` : ''}${nav.extra}`),
}));

beforeEach(() => {
  nav.section = 'node-mode';
  nav.extra = '';
  nav.replace = () => {};
  nav.back = () => {};
  nav.depth = 0;
});

afterEach(() => {
  cleanup();
  window.localStorage.clear();
  failNext = false;
});

type Call = { method: string; body: unknown };

// The next recorded call fails one time.
let failNext = false;

/** Records each call, and fails the next one when failNext is set. */
function gate(calls: Call[]) {
  return <T,>(method: string, body: unknown, result: T): T => {
    calls.push({ method, body });
    if (failNext) {
      failNext = false;
      throw new ConnectError('wallet is locked', Code.FailedPrecondition);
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
      setNodeMode: (req) => {
        check('setNodeMode', { mode: req.mode }, {});
        mode = req.mode;
        return {};
      },
      listWallets: () => ({ wallets, activeWalletId: 'w1' }),
      getWalletStatus: () => ({ state: WalletState.UNLOCKED, encrypted: true }),
      getRemoteEnforcer: () => ({ url: 'https://default:1', isOverride: false }),
      setRemoteEnforcer: (req) => check('setRemoteEnforcer', { url: req.url }, {}),
      updateWalletMetadata: (req) =>
        check(
          'updateWalletMetadata',
          { id: req.walletId, name: req.name, ...(req.removePicture ? { removePicture: true } : {}) },
          {},
        ),
      getWalletPicture: (req) => {
        calls.push({ method: 'getWalletPicture', body: { id: req.walletId } });
        return { png: new Uint8Array([137, 80, 78, 71]) };
      },
      getBalance: () => ({ confirmedSats: 100000000, unconfirmedSats: 0, immatureSats: 0 }),
      deleteWallet: (req) => check('deleteWallet', { id: req.walletId }, {}),
      listCoreVariants: () => ({ variants: [] }),
    });
    service(BitcoinConfService, {
      getBitcoinConfig: (_) =>
        check('getBitcoinConfig', {}, {
          network: o.network ?? 'regtest',
          hasPrivateConf: o.privateConf ?? false,
          defaultDatadir: '/data',
        }),
      getBitcoinNetworkInfo: (_) =>
        check('getBitcoinNetworkInfo', {}, { network: o.network ?? 'regtest', hasPrivateConf: o.privateConf ?? false }),
      prepareNetworkChange: (req) => check('prepareNetworkChange', { network: req.network }, {}),
      getBitcoinDataDir: () => ({
        network: o.network ?? 'regtest',
        dataDir,
        pickedDir: dataDir.replace(/\/ecash$/, ''),
        hasPrivateConf: o.privateConf ?? false,
      }),
      setBitcoinConfigDataDir: (req) => {
        check('setBitcoinConfigDataDir', { dataDir: req.dataDir, network: req.network }, {});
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
      setParanoidMode: (req) => {
        check('setParanoidMode', { enabled: req.enabled }, {});
        paranoid = req.enabled;
        return {};
      },
      restartL1: (_) => check('restartL1', {}, {}),
      startWithL1: (req) => check('startWithL1', { target: req.target }, {}),
      getDatadirNetwork: () => ({}),
      getSnapshotStatus: () => ({}),
      gatherFilesToDelete: (req) =>
        check('gatherFilesToDelete', { binaries: req.items.map((i) => i.binary) }, {
          files: [
            { path: '/node/regtest', deletionType: DeletionType.DATA, isDirectory: true },
            { path: '/node/wallet.db', deletionType: DeletionType.WALLET },
          ],
        }),
      async *deleteFiles(req) {
        check('deleteFiles', { count: req.items.length }, {});
        await o.deleteGate;
        yield { path: '/node/regtest', error: '' };
        yield { path: '/node/wallet.db', error: '' };
      },
    });
  });
  const bitwindowd = createRouterTransport(({ service }) => {
    service(BitwindowdService, {
      updateNetwork: (req) => check('updateNetwork', { network: req.network, networkId: req.networkId }, {}),
    });
    service(WalletService, {
      createBackup: (_) => check('createBackup', {}, { backupData: new Uint8Array([1, 2]) }),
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
    const sections = within(screen.getByRole('navigation', { name: 'Settings sections' }));
    expect(sections.getByRole('button', { name: 'Node Mode' }).parentElement?.getAttribute('aria-current')).toBe('page');
    expect(screen.getByRole('region', { name: 'Node Mode' })).toBeTruthy();
    expect(sections.getAllByRole('button').map((b) => b.getAttribute('aria-label'))).toEqual([
      'Node Mode',
      'Network',
      'Soft Forks',
      'Wallet',
      'Appearance',
      'Advanced',
      'Reset',
      'About',
    ]);
    fireEvent.click(sections.getByRole('button', { name: 'Reset' }));
    expect(replaced).toEqual(['/settings?section=reset']);
  });

  it('closes the open section with its close button', async () => {
    const replaced: string[] = [];
    nav.replace = (path) => replaced.push(path);
    setup(<Settings />);
    press('Close');
    expect(screen.queryByRole('region', { name: 'Node Mode' })).toBeNull();
    expect(replaced).toEqual(['/settings']);
  });

  it('goes back to the page before from the close button of a section that a link opened', () => {
    const replaced: string[] = [];
    let backs = 0;
    nav.replace = (path) => replaced.push(path);
    nav.back = () => backs++;
    nav.depth = 1;
    nav.section = 'soft-forks';
    setup(<Settings />);
    press('Close');
    expect(backs).toBe(1);
    expect(replaced).toEqual([]);
  });

  it('goes to the list from the close button of a section that the list opened', () => {
    const replaced: string[] = [];
    let backs = 0;
    nav.replace = (path) => replaced.push(path);
    nav.back = () => backs++;
    nav.depth = 1;
    setup(<Settings />);
    fireEvent.click(within(screen.getByRole('navigation', { name: 'Settings sections' })).getByRole('button', { name: 'About' }));
    press('Close');
    expect(backs).toBe(0);
    expect(replaced).toEqual(['/settings?section=about', '/settings']);
  });
});

describe('Node mode', () => {
  it('switches to light mode and starts the remote enforcer', async () => {
    const calls = setup(<Settings />, { remote: true, walletType: WalletType.ELECTRUM });
    const toggle = await screen.findByRole('switch', { name: 'Full Node' });
    await waitFor(() => expect(toggle.getAttribute('aria-checked')).toBe('true'));
    fireEvent.click(within(toggle).getByRole('button'));
    const panel = screen.getByRole('region', { name: 'Switch to Light Mode' });
    expect(panel.textContent).toContain('No wallet and no key is deleted.');
    press('Switch');
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Switch to Light Mode' })).toBeNull());
    expect(signed(calls, 'setNodeMode').map((c) => c.body)).toEqual([{ mode: NodeMode.LIGHT }]);
    expect(signed(calls, 'startWithL1')).toEqual([{ method: 'startWithL1', body: { target: 'enforcer' } }]);
    await waitFor(() => expect(screen.getByRole('switch', { name: 'Full Node' }).getAttribute('aria-checked')).toBe('false'));
  });

  it('keeps full mode while the active wallet needs Bitcoin Core', async () => {
    setup(<Settings />);
    const toggle = await screen.findByRole('switch', { name: 'Full Node' });
    await waitFor(() => expect(toggle.getAttribute('aria-checked')).toBe('true'));
    fireEvent.click(within(toggle).getByRole('button'));
    expect(await screen.findByText(/Switch to an Electrum wallet first/)).toBeTruthy();
    expect(screen.queryByRole('region', { name: 'Switch to Light Mode' })).toBeNull();
  });
});

describe('Network', () => {
  const pick = async () => {
    const group = within(await screen.findByRole('region', { name: 'Bitcoin Network' }));
    await waitFor(() => expect(group.getByRole('button', { name: 'Network' }).textContent).toBe('Regtest'));
    fireEvent.click(group.getByRole('button', { name: 'Network' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Signet' }));
  };

  it('swaps the network through bitwindowd', async () => {
    nav.section = 'network';
    const calls = setup(<Settings />);
    await pick();
    expect(await screen.findByText('Switch Bitcoin Network')).toBeTruthy();
    press('Switch to Signet');
    expect(await screen.findByText('Network Switch Complete')).toBeTruthy();
    expect(screen.getByText('Switched from Regtest to Signet.')).toBeTruthy();
    expect(signed(calls, 'prepareNetworkChange')).toEqual([{ method: 'prepareNetworkChange', body: { network: 'signet' } }]);
    expect(signed(calls, 'updateNetwork')).toEqual([
      { method: 'updateNetwork', body: { network: 'signet', networkId: 'signet' } },
    ]);
    expect(signed(calls, 'getBitcoinConfig')).toEqual([]);
  });

  it('opens the switch from a link, and its back goes back in history', async () => {
    nav.section = 'network';
    nav.extra = '&page=network&to=signet';
    const back = vi.fn();
    nav.back = back;
    setup(<Settings />);
    expect(await screen.findByText('Switch Bitcoin Network')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Switch to Signet' })).toBeTruthy();
    press('Cancel');
    expect(back).toHaveBeenCalledTimes(1);
  });

  it('names an unknown network of a link', async () => {
    nav.section = 'network';
    nav.extra = '&page=network&to=nope';
    setup(<Settings />);
    expect(await screen.findByText('Network Switch Failed')).toBeTruthy();
    expect(screen.getByText('Unknown network: nope')).toBeTruthy();
  });

  it('stops at a private bitcoin.conf', async () => {
    nav.section = 'network';
    const calls = setup(<Settings />, { privateConf: true });
    await pick();
    press('Switch to Signet');
    expect(await screen.findByText(/Network is controlled by your bitcoin.conf file/)).toBeTruthy();
    expect(signed(calls, 'prepareNetworkChange')).toEqual([]);
    expect(signed(calls, 'updateNetwork')).toEqual([]);
    expect(signed(calls, 'getBitcoinNetworkInfo')).toEqual([{ method: 'getBitcoinNetworkInfo', body: {} }]);
  });
});

describe('Data directory', () => {
  it('hides the row on regtest with no data directory', async () => {
    nav.section = 'network';
    setup(<Settings />);
    await screen.findByRole('region', { name: 'Bitcoin Network' });
    await waitFor(() => expect(screen.queryByText('Data Directory')).toBeNull());
  });

  it('shows the default directory on mainnet', async () => {
    nav.section = 'network';
    setup(<Settings />, { network: 'mainnet' });
    const path = (await screen.findByRole('textbox', { name: 'Data Directory' })) as HTMLInputElement;
    expect(path.value).toBe('Default Directory');
    expect(screen.queryByRole('button', { name: 'Clear data directory' })).toBeNull();
  });

  it('changes the directory, then restarts Bitcoin Core', async () => {
    nav.section = 'network';
    const calls = setup(<Settings />, { dataDir: '/old' });
    const path = (await screen.findByRole('textbox', { name: 'Data Directory' })) as HTMLInputElement;
    expect(path.value).toBe('/old');
    expect(screen.getByText('Where Bitcoin Core writes chain data (2.5TB+ on mainnet)')).toBeTruthy();
    press('Change');
    expect(screen.getByRole('region', { name: 'Change Data Directory' })).toBeTruthy();
    type('Data Directory', '/new');
    press('Save');
    expect(await screen.findByText('Apply Changes')).toBeTruthy();
    expect(screen.getByText(/Bitcoin Core needs to restart for the new data directory/)).toBeTruthy();
    press('Restart Now');
    expect(await screen.findByText('Restart Complete')).toBeTruthy();
    expect(signed(calls, 'setBitcoinConfigDataDir').map((c) => c.body)).toEqual([{ dataDir: '/new', network: 'regtest' }]);
    expect(signed(calls, 'restartL1')).toEqual([{ method: 'restartL1', body: {} }]);
  });

  it('starts from the picked eCash folder and saves nothing when it stays the same', async () => {
    nav.section = 'network';
    const calls = setup(<Settings />, { network: 'ecash', dataDir: '/data/ecash' });
    const path = (await screen.findByRole('textbox', { name: 'Data Directory' })) as HTMLInputElement;
    expect(path.value).toBe('/data/ecash');
    press('Change');
    expect((screen.getByLabelText('Data Directory', { selector: 'input' }) as HTMLInputElement).value).toBe('/data');
    press('Save');
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Change Data Directory' })).toBeNull());
    expect(signed(calls, 'setBitcoinConfigDataDir')).toEqual([]);
    expect(screen.queryByText('Apply Changes')).toBeNull();
  });

  it('clears the directory with no restart', async () => {
    nav.section = 'network';
    const calls = setup(<Settings />, { network: 'mainnet', dataDir: '/old' });
    fireEvent.click(await screen.findByRole('button', { name: 'Clear data directory' }));
    fireEvent.click(within(screen.getByRole('region', { name: 'Clear Data Directory' })).getByRole('button', { name: 'Clear' }));
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Clear Data Directory' })).toBeNull());
    expect(signed(calls, 'setBitcoinConfigDataDir')).toEqual([
      { method: 'setBitcoinConfigDataDir', body: { dataDir: '', network: 'mainnet' } },
    ]);
    expect(signed(calls, 'restartL1')).toEqual([]);
    await waitFor(async () =>
      expect(((await screen.findByRole('textbox', { name: 'Data Directory' })) as HTMLInputElement).value).toBe(
        'Default Directory',
      ),
    );
  });

  it('shows a private bitcoin.conf with no Change button', async () => {
    nav.section = 'network';
    setup(<Settings />, { network: 'mainnet', dataDir: '/mine', privateConf: true });
    expect(await screen.findByText('Your own bitcoin.conf file controls the data directory')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Change' })).toBeNull();
  });
});

describe('Advanced', () => {
  it('turns paranoid mode on at once after a failed try', async () => {
    nav.section = 'advanced';
    const calls = setup(<Settings />);
    const toggle = await screen.findByRole('switch', { name: 'Paranoid Mode' });
    await waitFor(() => expect(within(toggle).queryByRole('button')).not.toBeNull());
    expect(toggle.getAttribute('aria-checked')).toBe('false');
    expect(screen.getByText(/Lock chains_config.json/)).toBeTruthy();
    failNext = true;
    fireEvent.click(within(toggle).getByRole('button'));
    expect(await screen.findByText('Wallet is locked')).toBeTruthy();
    fireEvent.click(within(toggle).getByRole('button'));
    await waitFor(() => expect(screen.getByRole('switch', { name: 'Paranoid Mode' }).getAttribute('aria-checked')).toBe('true'));
    expect(signed(calls, 'setParanoidMode').map((c) => c.body)).toEqual([{ enabled: true }, { enabled: true }]);
  });
});

describe('RemoteEnforcerDialog', () => {
  it('shows the endpoint and saves a new URL', async () => {
    const onClose = vi.fn();
    const calls = setup(<RemoteEnforcerDialog onClose={onClose} />);
    expect(screen.getByRole('region', { name: 'Remote Enforcer' })).toBeTruthy();
    expect(await screen.findByText('https://default:1')).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Use Default' }) as HTMLButtonElement).disabled).toBe(true);
    type('New URL', 'https://mine:2');
    press('Save');
    await waitFor(() => expect(onClose).toHaveBeenCalled());
    expect(signed(calls, 'setRemoteEnforcer')).toEqual([
      { method: 'setRemoteEnforcer', body: { url: 'https://mine:2' } },
    ]);
  });
});

describe('Wallet', () => {
  it('renames a wallet', async () => {
    nav.section = 'wallet';
    const calls = setup(<Settings />);
    fireEvent.click(await screen.findByRole('button', { name: 'Edit Main' }));
    const step = screen.getByRole('region', { name: 'Edit Wallet' });
    expect(within(step).getByRole('button', { name: 'Delete Wallet' })).toBeTruthy();
    type('Wallet Name', 'Savings');
    press('Save');
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Edit Wallet' })).toBeNull());
    expect(signed(calls, 'updateWalletMetadata')).toEqual([
      { method: 'updateWalletMetadata', body: { id: 'w1', name: 'Savings' } },
    ]);
  });

  it('shows the saved picture and removes it', async () => {
    nav.section = 'wallet';
    const calls = setup(<Settings />, { picture: true });
    fireEvent.click(await screen.findByRole('button', { name: 'Edit Main' }));
    const step = screen.getByRole('region', { name: 'Edit Wallet' });
    expect(within(step).getByText('Your own picture for this wallet')).toBeTruthy();
    await waitFor(() => expect(signed(calls, 'getWalletPicture')).not.toHaveLength(0));
    await waitFor(() => expect(step.innerHTML).toContain('data:image/png;base64,iVBORw=='));
    fireEvent.click(within(step).getByRole('button', { name: 'Remove Picture' }));
    expect(within(step).queryByRole('button', { name: 'Remove Picture' })).toBeNull();
    expect(step.innerHTML).not.toContain('data:image/png');
    press('Save');
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Edit Wallet' })).toBeNull());
    expect(signed(calls, 'updateWalletMetadata')).toEqual([
      { method: 'updateWalletMetadata', body: { id: 'w1', name: 'Main', removePicture: true } },
    ]);
  });

  it('reads no picture for a wallet with none', async () => {
    nav.section = 'wallet';
    const calls = setup(<Settings />);
    fireEvent.click(await screen.findByRole('button', { name: 'Edit Main' }));
    const step = screen.getByRole('region', { name: 'Edit Wallet' });
    expect(within(step).queryByRole('button', { name: 'Remove Picture' })).toBeNull();
    expect(signed(calls, 'getWalletPicture')).toEqual([]);
  });

  it('names the balance before a delete', async () => {
    nav.section = 'wallet';
    const calls = setup(<Settings />);
    fireEvent.click(await screen.findByRole('button', { name: 'Edit Main' }));
    press('Delete Wallet');
    const panel = screen.getByRole('region', { name: 'Delete Main?' });
    await waitFor(() => expect(panel.textContent).toContain('Main holds'));
    fireEvent.click(within(panel).getByRole('button', { name: 'Delete Wallet' }));
    await waitFor(() => expect(signed(calls, 'deleteWallet')).toHaveLength(1));
    expect(signed(calls, 'deleteWallet')[0].body).toEqual({ id: 'w1' });
  });

  it('opens Change Password over the section, and goes back to it', async () => {
    nav.section = 'wallet';
    setup(<Settings />);
    fireEvent.click(await screen.findByRole('button', { name: 'Change Password' }));
    const panel = screen.getByRole('region', { name: 'Change Password' });
    fireEvent.click(within(panel).getByRole('button', { name: 'Back' }));
    expect(screen.queryByRole('region', { name: 'Change Password' })).toBeNull();
    expect(screen.getByRole('region', { name: 'Wallet' })).toBeTruthy();
  });

  it('downloads a backup', async () => {
    nav.section = 'wallet';
    const created = vi.fn(() => 'blob:x');
    URL.createObjectURL = created;
    URL.revokeObjectURL = vi.fn();
    const calls = setup(<Settings />);
    expect(await screen.findByText(/^Active · 1\./)).toBeTruthy();
    press('Create Backup');
    expect(screen.getByRole('heading', { name: 'Backup Your Wallet' })).toBeTruthy();
    press('Create Backup');
    expect(await screen.findByText('Backup Complete!')).toBeTruthy();
    expect(created).toHaveBeenCalled();
    expect(signed(calls, 'createBackup')).toHaveLength(1);
  });
});

describe('Backup folder', () => {
  afterEach(() => {
    delete (window as unknown as { showDirectoryPicker?: unknown }).showDirectoryPicker;
  });

  it('writes the backup to the folder the user picks, and waits for a folder', async () => {
    nav.section = 'wallet';
    const written: unknown[] = [];
    const names: string[] = [];
    const folder = {
      name: 'Backups',
      getFileHandle: async (name: string) => {
        names.push(name);
        return { createWritable: async () => ({ write: async (d: unknown) => void written.push(d), close: async () => {} }) };
      },
    };
    (window as unknown as { showDirectoryPicker: () => Promise<unknown> }).showDirectoryPicker = async () => folder;
    setup(<Settings />);
    expect(await screen.findByText(/^Active · 1\./)).toBeTruthy();
    press('Create Backup');
    const create = () => screen.getAllByRole('button', { name: 'Create Backup' }).at(-1) as HTMLButtonElement;
    expect(create().disabled).toBe(true);
    expect(screen.getByText('Select a folder')).toBeTruthy();
    await act(async () => fireEvent.click(screen.getByRole('button', { name: /Save Location/ })));
    expect(screen.getByText('Backups')).toBeTruthy();
    expect(create().disabled).toBe(false);
    fireEvent.click(create());
    expect(await screen.findByText('Backup Complete!')).toBeTruthy();
    expect(names[0]).toMatch(/^bitwindow-backup-\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}\.zip$/);
    expect(screen.getByText(`Backups/${names[0]}`)).toBeTruthy();
    expect(written).toEqual([new Uint8Array([1, 2])]);
  });
});

describe('About', () => {
  it('shows the build of the app', async () => {
    nav.section = 'about';
    setup(<Settings />);
    const panel = screen.getByRole('region', { name: 'About' });
    for (const label of ['Application', 'Version', 'Build Date', 'Commit']) {
      expect(within(panel).getByText(label)).toBeTruthy();
    }
  });
});

describe('Appearance', () => {
  it('selects the theme and the font', async () => {
    nav.section = 'appearance';
    setup(<Settings />);
    expect(screen.getByRole('button', { name: 'Mode' }).textContent).toBe('System');
    fireEvent.click(screen.getByRole('button', { name: 'Mode' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Dark' }));
    expect(JSON.parse(window.localStorage.getItem(appearanceKey) ?? '{}')).toEqual({ theme: 'dark', font: 'sans' });
    expect(screen.getByText('Modern · Dark')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Font' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'IBM Plex Mono' }));
    expect(document.documentElement.dataset.font).toBe('mono');
  });

  it('selects the unit of the amounts', () => {
    nav.section = 'appearance';
    setup(<Settings />);
    expect(screen.getByRole('button', { name: 'Unit' }).textContent).toBe('ECX');
    fireEvent.click(screen.getByRole('button', { name: 'Unit' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Szats' }));
    expect(window.localStorage.getItem(unitKey)).toBe('subunit');
    expect(screen.getByRole('button', { name: 'Unit' }).textContent).toBe('Szats');
    window.localStorage.removeItem(unitKey);
  });
});

describe('Reset', () => {
  it('lists the files, then deletes them after a failed try', async () => {
    nav.section = 'reset';
    let release = () => {};
    const gate = new Promise<void>((resolve) => {
      release = resolve;
    });
    const calls = setup(<Settings />, { deleteGate: gate });
    expect((screen.getByRole('button', { name: 'Reset Selected' }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.click(within(screen.getByRole('switch', { name: 'Blockchain Data' })).getByRole('button'));
    fireEvent.click(within(screen.getByRole('switch', { name: 'BitWindow Settings' })).getByRole('button'));
    press('Reset Selected');
    const tree = await screen.findByRole('list', { name: 'Paths' });
    expect(within(tree).getAllByRole('listitem').map((l) => l.textContent)).toEqual([
      '└── /',
      '    └── node/',
      '        ├── regtest/',
      '        └── wallet.db',
    ]);
    expect(screen.getByText('The following 2 items will be deleted or moved:')).toBeTruthy();
    expect(signed(calls, 'gatherFilesToDelete')).toEqual([
      {
        method: 'gatherFilesToDelete',
        body: { binaries: [BinaryType.BITCOIND, BinaryType.ENFORCER, BinaryType.BITWINDOWD, BinaryType.DRIVECHAIND] },
      },
    ]);
    failNext = true;
    press('Reset 2 Items');
    expect(await screen.findByText(/wallet is locked/i)).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Cancel' }) as HTMLButtonElement).disabled).toBe(false);
    await act(async () => press('Reset 2 Items'));
    expect((screen.getByRole('button', { name: 'Cancel' }) as HTMLButtonElement).disabled).toBe(true);
    expect((screen.getByRole('button', { name: 'Back' }) as HTMLButtonElement).disabled).toBe(true);
    expect(screen.getByText('Stopping binaries...')).toBeTruthy();
    release();
    expect(await screen.findByText('Reset Complete')).toBeTruthy();
    expect(screen.getByText('Reset 2 items')).toBeTruthy();
    expect(signed(calls, 'deleteFiles')).toHaveLength(2);
  });
});
