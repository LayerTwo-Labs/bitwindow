import { create } from '@bufbuild/protobuf';
import { afterEach, describe, expect, it } from 'vitest';
import { GetBitcoinConfigResponseSchema } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { BinaryType, ChainSyncSchema, DeletionType, GetSnapshotStatusResponseSchema } from '@/gen/orchestrator/v1/orchestrator_pb';
import { NodeMode, WalletMetadataSchema, WalletType } from '@/gen/walletmanager/v1/walletmanager_pb';
import { appearanceKey, parseAppearance, readAppearance, storeAppearance } from '@/lib/appearance';
import { remoteEnforcerEditable, softForkStatus, softForks } from '@/lib/overview';
import {
  activeWalletNeedsCore,
  dataDirDescription,
  deleteBlockedReason,
  deleteWalletSubtitle,
  firstBootMode,
  fullModeNeedsDataDir,
  hasResetSelection,
  noReset,
  obliterates,
  resetButtonLabel,
  resetRequest,
  resetStatusText,
  resetTitle,
  restartSubtitle,
  restartTitle,
  sectionFromQuery,
  passkeyCountText,
  passkeySubtitle,
  sectionsInMode,
  settingsPath,
  settingsSections,
  showsDataDir,
  snapshotSource,
  snapshotStatusText,
  swapSubtitle,
  usesEnforcer,
} from '@/lib/settings';
import { pictureSideFor } from '@/lib/wallet-picture';

afterEach(() => window.localStorage.clear());

const wallet = (id: string, extra: Partial<{ isStarter: boolean; walletType: WalletType; name: string }> = {}) =>
  create(WalletMetadataSchema, { id, name: id, walletType: WalletType.ENFORCER, ...extra });

describe('settings sections', () => {
  it('reads a known section from the query and builds its path', () => {
    expect(sectionFromQuery('network')).toBe('network');
    expect(sectionFromQuery('about')).toBe('about');
    expect(sectionFromQuery('help')).toBeNull();
    expect(sectionFromQuery(null)).toBeNull();
    expect(settingsPath('soft-forks')).toBe('/settings?section=soft-forks');
  });
});

describe('node mode', () => {
  it('starts the enforcer in full mode and in light mode with a remote enforcer', () => {
    expect(usesEnforcer(NodeMode.FULL, false)).toBe(true);
    expect(usesEnforcer(NodeMode.LIGHT, true)).toBe(true);
    expect(usesEnforcer(NodeMode.LIGHT, false)).toBe(false);
  });

  it('records light mode after a reset only with no wallet', () => {
    expect(firstBootMode(true, false)).toBe(NodeMode.LIGHT);
    expect(firstBootMode(true, true)).toBe(NodeMode.FULL);
    expect(firstBootMode(false, false)).toBe(NodeMode.FULL);
  });

  it('finds a Core wallet as the active wallet', () => {
    const wallets = [wallet('a'), wallet('b', { walletType: WalletType.ELECTRUM })];
    expect(activeWalletNeedsCore(wallets, 'a')).toBe(true);
    expect(activeWalletNeedsCore(wallets, 'b')).toBe(false);
    expect(activeWalletNeedsCore(wallets, undefined)).toBe(false);
  });

  it('asks for a data directory only on mainnet with no private conf and no directory', () => {
    const config = (extra: object) =>
      create(GetBitcoinConfigResponseSchema, { network: 'mainnet', defaultDatadir: '', hasPrivateConf: false, ...extra });
    expect(fullModeNeedsDataDir(config({}))).toBe(true);
    expect(fullModeNeedsDataDir(config({ defaultDatadir: '/data' }))).toBe(false);
    expect(fullModeNeedsDataDir(config({ hasPrivateConf: true }))).toBe(false);
    expect(fullModeNeedsDataDir(config({ network: 'signet' }))).toBe(false);
  });
});

describe('network', () => {
  it('names the swap', () => {
    expect(swapSubtitle('ready', 'signet', 'regtest', null)).toContain('swap bitcoind to regtest');
    expect(swapSubtitle('done', 'signet', 'regtest', null)).toBe('Switched from signet to regtest.');
    expect(swapSubtitle('failed', 'signet', 'regtest', 'boom')).toBe('boom');
  });

  it('tells a URL from a file path', () => {
    expect(snapshotSource(' https://x/s.dat ')).toEqual({ url: 'https://x/s.dat', path: '' });
    expect(snapshotSource('/tmp/s.dat')).toEqual({ url: '', path: '/tmp/s.dat' });
  });

  it('shows the snapshot state', () => {
    const status = (extra: object) => create(GetSnapshotStatusResponseSchema, extra);
    expect(snapshotStatusText(undefined)).toBeNull();
    expect(snapshotStatusText(status({}))).toBe('No snapshot is published for this network.');
    expect(snapshotStatusText(status({ availableUrl: 'u', availableHeight: 5 }))).toContain('block 5');
    expect(snapshotStatusText(status({ hasActiveSnapshot: true, activeHeight: 9, activeVerificationProgress: 0.5 }))).toContain(
      '50.0%',
    );
  });
});

describe('soft forks', () => {
  it('counts BIP300+301 as enforced by a remote enforcer that serves the node', () => {
    const remote = { full: false, remoteEnforcerAvailable: true };
    const synced = create(ChainSyncSchema, { blocks: 300, headers: 300 });
    expect(softForkStatus(softForks[0], remote, undefined, synced)).toEqual({
      label: 'Enforcing',
      detail: 'Remote enforcer · block 300',
      tone: 'success',
    });
  });

  it('lets the user edit the remote enforcer only for BIP300+301 in light mode', () => {
    const [bip300, coming] = softForks;
    expect(remoteEnforcerEditable(bip300, false)).toBe(true);
    expect(remoteEnforcerEditable(bip300, true)).toBe(false);
    expect(remoteEnforcerEditable(coming, false)).toBe(false);
    expect(remoteEnforcerEditable(bip300, false, 'public')).toBe(false);
  });
});

describe('reset', () => {
  it('keeps the Bitcoin Core wallet and adds the sidechains only when asked', () => {
    const request = resetRequest({ ...noReset, data: true, wallet: true });
    expect(request.map((r) => r.binary)).toEqual([
      BinaryType.BITCOIND,
      BinaryType.ENFORCER,
      BinaryType.BITWINDOWD,
      BinaryType.DRIVECHAIND,
    ]);
    expect(request[0].deletions).toEqual([DeletionType.DATA]);
    expect(request[1].deletions).toEqual([DeletionType.DATA, DeletionType.WALLET]);
    expect(resetRequest({ ...noReset, sidechains: true, logs: true })).toHaveLength(13);
  });

  it('needs a deletion kind and finds obliterate', () => {
    expect(hasResetSelection(noReset)).toBe(false);
    expect(hasResetSelection({ ...noReset, sidechains: true })).toBe(false);
    expect(hasResetSelection({ ...noReset, logs: true })).toBe(true);
    expect(obliterates({ software: true, data: true, logs: true, settings: true, wallet: true, sidechains: true })).toBe(true);
  });

  it('names the steps of the reset page', () => {
    const items = [
      { path: '/a', isDirectory: false, isWallet: false, status: 'success' as const },
      { path: '/w', isDirectory: true, isWallet: true, status: 'error' as const },
    ];
    expect(resetTitle(false, 0)).toBe('Confirm Deletion');
    expect(resetTitle(true, 1)).toBe('Reset Partially Complete');
    expect(resetButtonLabel(items)).toBe('Reset 2 Items');
    expect(resetStatusText(items, false, false, 0)).toBe('The following 2 items will be deleted or moved:');
    expect(resetStatusText(items, true, false, 0)).toBe('Deleting: 1 / 2');
    expect(resetStatusText(items, false, true, 0)).toBe('Reset 1 items, 1 failed');
  });
});

describe('wallet', () => {
  it('blocks the delete of the starter wallet while other wallets exist', () => {
    const starter = wallet('s', { isStarter: true, name: 'Main' });
    expect(deleteBlockedReason([starter, wallet('b')], starter)).toBe(
      'Main makes the sidechain starters. Delete the other wallets first.',
    );
    expect(deleteBlockedReason([starter], starter)).toBeNull();
  });

  it('names the balance before a delete', () => {
    expect(deleteWalletSubtitle('Main', '1 BTC')).toBe('Main holds 1 BTC. The wallet leaves this computer. Its backup is the only way back.');
    expect(deleteWalletSubtitle('Main', null)).toBe('The wallet leaves this computer. Its backup is the only way back.');
  });
});

describe('appearance', () => {

  it('reads bad values as the defaults', () => {
    expect(parseAppearance(null)).toEqual({ theme: 'system', font: 'sans' });
    expect(parseAppearance('nope')).toEqual({ theme: 'system', font: 'sans' });
    expect(parseAppearance('{"theme":"dark","font":"mono"}')).toEqual({ theme: 'dark', font: 'mono' });
  });

  it('stores the choice and sets it on the page', () => {
    storeAppearance({ theme: 'dark', font: 'mono' });
    expect(window.localStorage.getItem(appearanceKey)).toBe('{"theme":"dark","font":"mono"}');
    expect(document.documentElement.dataset.theme).toBe('dark');
    expect(document.documentElement.dataset.font).toBe('mono');
    expect(readAppearance()).toEqual({ theme: 'dark', font: 'mono' });
  });
});

describe('data directory', () => {
  it('shows the row on mainnet and eCash, or when a directory is set', () => {
    expect(showsDataDir('mainnet', '')).toBe(true);
    expect(showsDataDir('ecash', '')).toBe(true);
    expect(showsDataDir('regtest', '')).toBe(false);
    expect(showsDataDir('signet', '/data')).toBe(true);
    expect(dataDirDescription(true)).toBe('Your own bitcoin.conf file controls the data directory');
    expect(dataDirDescription(false)).toBe('Where Bitcoin Core writes chain data (2.5TB+ on mainnet)');
  });

  it('names each state of the restart page', () => {
    expect(restartTitle('ready')).toBe('Apply Changes');
    expect(restartTitle('done')).toBe('Restart Complete');
    expect(restartTitle('failed')).toBe('Restart Failed');
    expect(restartSubtitle('ready', 'why', null)).toBe('why');
    expect(restartSubtitle('running', 'why', null)).toContain('Stopping Enforcer and Bitcoin Core');
    expect(restartSubtitle('failed', 'why', 'boom')).toBe('boom');
    expect(restartSubtitle('done', 'why', null)).toBe('Bitcoin Core and Enforcer have been restarted.');
  });
});

describe('wallet picture window', () => {
  it('fills the step card on a big window and keeps the step on a low or narrow one', () => {
    expect(pictureSideFor({ width: 1440, height: 900 })).toBe(432);
    expect(pictureSideFor({ width: 390, height: 844 })).toBe(294);
    expect(pictureSideFor({ width: 1440, height: 600 })).toBe(220);
    expect(pictureSideFor({ width: 150, height: 300 })).toBe(120);
  });
});

describe('sections in mode', () => {
  it('keeps every section in node mode and hides the node sections in public mode', () => {
    expect(sectionsInMode('node').map((s) => s.id)).toEqual(settingsSections.map((s) => s.id).filter((id) => id !== 'passkeys'));
    expect(sectionsInMode('public').map((s) => s.id)).toEqual(['soft-forks', 'wallet', 'passkeys', 'appearance', 'about']);
    expect(sectionFromQuery('passkeys', 'node')).toBeNull();
    expect(sectionFromQuery('passkeys', 'public')).toBe('passkeys');
    expect(sectionFromQuery('network', 'public')).toBeNull();
    expect(sectionFromQuery('wallet', 'public')).toBe('wallet');
  });

  it('counts passkeys and marks the passkey of this session', () => {
    expect(passkeyCountText(1)).toBe('1 passkey');
    expect(passkeyCountText(2)).toBe('2 passkeys');
    expect(passkeySubtitle(new Date(2026, 11, 3), true)).toBe('Added 3 Dec 2026 · This session');
    expect(passkeySubtitle(new Date(2026, 11, 12), false)).toBe('Added 12 Dec 2026');
  });
});
