import type { MessageInitShape } from '@bufbuild/protobuf';
import type { GetBitcoinConfigResponse } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import {
  BinaryType,
  DeletionType,
  type GetSnapshotStatusResponse,
  type SingleDeletionSchema,
} from '@/gen/orchestrator/v1/orchestrator_pb';
import { NodeMode, type WalletMetadata, WalletType } from '@/gen/walletmanager/v1/walletmanager_pb';
import { formatDate } from '@/lib/format';
import { type AppMode, appMode } from '@/lib/mode';

export const settingsSections = [
  { id: 'node-mode', label: 'Node Mode' },
  { id: 'network', label: 'Network' },
  { id: 'soft-forks', label: 'Soft Forks' },
  { id: 'wallet', label: 'Wallet' },
  { id: 'passkeys', label: 'Passkeys' },
  { id: 'appearance', label: 'Appearance' },
  { id: 'advanced', label: 'Advanced' },
  { id: 'reset', label: 'Reset' },
  { id: 'about', label: 'About' },
] as const;

export type SettingsSectionId = (typeof settingsSections)[number]['id'];

/** The node runs on the server in public mode, so the user cannot change it. */
const publicSections: ReadonlySet<SettingsSectionId> = new Set(['soft-forks', 'wallet', 'passkeys', 'appearance', 'about']);

/** Only a public mode account has passkeys. */
const publicOnlySections: ReadonlySet<SettingsSectionId> = new Set(['passkeys']);

/** The settings sections that exist in mode. */
export function sectionsInMode(mode: AppMode = appMode): readonly (typeof settingsSections)[number][] {
  return settingsSections.filter((s) => (mode === 'node' ? !publicOnlySections.has(s.id) : publicSections.has(s.id)));
}

export function sectionFromQuery(value: string | null, mode: AppMode = appMode): SettingsSectionId | null {
  return sectionsInMode(mode).find((s) => s.id === value)?.id ?? null;
}

export function settingsPath(section: SettingsSectionId): string {
  return `/settings?section=${section}`;
}

export function nodeModeDescription(remoteEnforcerAvailable: boolean): string {
  return remoteEnforcerAvailable
    ? 'Both modes run local sidechains. Light mode uses a remote enforcer and an Electrum Bitcoin wallet.'
    : 'Light mode uses an Electrum Bitcoin wallet.';
}

export const lightModeStopsCore =
  'Your active wallet is served by Bitcoin Core, which light mode stops. Switch to an Electrum wallet first.';

/** The title and text of the dialog that confirms a node mode switch. */
export function nodeModeConfirm(toFull: boolean, remoteEnforcerAvailable: boolean): { title: string; text: string } {
  if (toFull) {
    return {
      title: 'Switch to Full Node',
      text: 'BitWindow downloads Bitcoin Core and the enforcer, then syncs the chain. That takes hours and hundreds of gigabytes. You can leave this page while it runs.',
    };
  }
  return {
    title: 'Switch to Light Mode',
    text: remoteEnforcerAvailable
      ? 'BitWindow stops Bitcoin Core and the local enforcer. Local sidechains use the remote enforcer. Your Bitcoin wallet uses Electrum. Your chain data stays on disk.'
      : 'BitWindow stops Bitcoin Core and the local enforcer. Your Bitcoin wallet uses Electrum. Your chain data stays on disk.',
  };
}

/** True when the node runs an enforcer in the mode, so a switch starts it. */
export function usesEnforcer(mode: NodeMode, remoteEnforcerAvailable: boolean): boolean {
  return mode === NodeMode.FULL || (mode === NodeMode.LIGHT && remoteEnforcerAvailable);
}

/** The mode to record when a reset deleted the recorded one. */
export function firstBootMode(lightModeAvailable: boolean, hasWallet: boolean): NodeMode {
  return lightModeAvailable && !hasWallet ? NodeMode.LIGHT : NodeMode.FULL;
}

export function activeWalletNeedsCore(wallets: WalletMetadata[], activeId: string | undefined): boolean {
  const active = wallets.find((w) => w.id === activeId);
  return active !== undefined && active.walletType !== WalletType.ELECTRUM;
}

export function activeWalletIsElectrum(wallets: WalletMetadata[], activeId: string | undefined): boolean {
  return wallets.find((w) => w.id === activeId)?.walletType === WalletType.ELECTRUM;
}

function usesMainnetDatadir(network: string): boolean {
  return network === 'mainnet' || network === 'ecash';
}

export function dataDirFor(config: GetBitcoinConfigResponse, network: string): string {
  return network === 'ecash' ? config.ecashDatadir : config.defaultDatadir;
}

/** True when full mode on the current network has no data directory yet. */
export function fullModeNeedsDataDir(config: GetBitcoinConfigResponse): boolean {
  return !config.hasPrivateConf && usesMainnetDatadir(config.network) && dataDirFor(config, config.network) === '';
}

export function dataDirPrompt(networkName: string): string {
  return `${networkName} requires a data directory to store blockchain data.\nThis will require significant disk space (700GB+ for mainnet).`;
}

export const paranoidModeText =
  'Lock chains_config.json. Edit the file by hand to change download URLs or versions. Takes effect on next launch.';

/** True when the network settings show the data directory row. */
export function showsDataDir(network: string, dataDir: string): boolean {
  return usesMainnetDatadir(network) || dataDir !== '';
}

export function dataDirDescription(privateConf: boolean): string {
  return privateConf
    ? 'Your own bitcoin.conf file controls the data directory'
    : 'Where Bitcoin Core writes chain data (2.5TB+ on mainnet)';
}

export const dataDirRestartReason =
  'Bitcoin Core needs to restart for the new data directory to take effect. The new chain data will be written to the path you just chose.';

export function restartTitle(state: StepState): string {
  switch (state) {
    case 'done':
      return 'Restart Complete';
    case 'failed':
      return 'Restart Failed';
    default:
      return 'Apply Changes';
  }
}

export function restartSubtitle(state: StepState, reason: string, error: string | null): string {
  switch (state) {
    case 'done':
      return 'Bitcoin Core and Enforcer have been restarted.';
    case 'failed':
      return error ?? '';
    case 'running':
      return 'Stopping Enforcer and Bitcoin Core, then starting them on the new configuration...';
    default:
      return reason;
  }
}

export const privateConfText =
  'Network is controlled by your bitcoin.conf file. To change network in bitwindow, delete your own bitcoin.conf file and restart.';

export type StepState = 'ready' | 'running' | 'done' | 'failed';

export function swapTitle(state: StepState): string {
  switch (state) {
    case 'done':
      return 'Network Switch Complete';
    case 'failed':
      return 'Network Switch Failed';
    default:
      return 'Switch Bitcoin Network';
  }
}

export function swapSubtitle(state: StepState, from: string, to: string, error: string | null): string {
  switch (state) {
    case 'done':
      return `Switched from ${from} to ${to}.`;
    case 'failed':
      return error ?? '';
    case 'running':
      return `Switching from ${from} to ${to}...`;
    default:
      return `BitWindow will swap bitcoind to ${to} and reload its data — the app stays open.`;
  }
}

export function snapshotStatusText(status: GetSnapshotStatusResponse | undefined): string | null {
  if (!status) {
    return null;
  }
  if (status.hasActiveSnapshot) {
    if (status.activeValidated) {
      return `Snapshot loaded and fully validated (block ${status.activeHeight}).`;
    }
    const pct = (status.activeVerificationProgress * 100).toFixed(1);
    return `Snapshot active at block ${status.activeHeight}, validating history in the background (${pct}%).`;
  }
  if (status.availableUrl !== '') {
    return `Published snapshot for this network: block ${status.availableHeight}.`;
  }
  return 'No snapshot is published for this network.';
}

/** A URL is downloaded; any other text is a file on the node. */
export function snapshotSource(text: string): { url: string; path: string } {
  const source = text.trim();
  const isUrl = source.startsWith('http://') || source.startsWith('https://');
  return isUrl ? { url: source, path: '' } : { url: '', path: source };
}

export function snapshotTitle(state: StepState): string {
  switch (state) {
    case 'done':
      return 'Snapshot Applied';
    case 'failed':
      return 'Snapshot Failed';
    default:
      return 'Load UTXO Snapshot';
  }
}

export function snapshotSubtitle(state: StepState, status: string, error: string | null): string {
  switch (state) {
    case 'done':
      return 'Bitcoin Core accepted the snapshot and finished loading it. It now validates at the tip while the rest of history backfills in the background.';
    case 'failed':
      return error ?? '';
    case 'running':
      return status !== '' ? status : 'Handing the snapshot to Bitcoin Core...';
    default:
      return 'Bitcoin Core will read this snapshot and start validating at the tip. Nothing is deleted, and your wallets are not touched.';
  }
}

export type ResetChoice = {
  software: boolean;
  data: boolean;
  logs: boolean;
  settings: boolean;
  wallet: boolean;
  sidechains: boolean;
};

export const noReset: ResetChoice = {
  software: false,
  data: false,
  logs: false,
  settings: false,
  wallet: false,
  sidechains: false,
};

export function obliterates(choice: ResetChoice): boolean {
  return Object.values(choice).every(Boolean);
}

export function hasResetSelection(choice: ResetChoice): boolean {
  return choice.software || choice.data || choice.logs || choice.settings || choice.wallet;
}

const coreBinaries = [BinaryType.BITCOIND, BinaryType.ENFORCER, BinaryType.BITWINDOWD, BinaryType.DRIVECHAIND];

const sidechainBinaries = [
  BinaryType.THUNDER,
  BinaryType.TRUTHCOIN,
  BinaryType.PHOTON,
  BinaryType.BITNAMES,
  BinaryType.BITASSETS,
  BinaryType.COINSHIFT,
  BinaryType.ZSIDE,
  BinaryType.BBC,
  BinaryType.SIDEPOT,
];

/** One deletion per binary. Bitcoin Core keeps its wallet; other wallets move to wallet_backups/. */
export function resetRequest(choice: ResetChoice): MessageInitShape<typeof SingleDeletionSchema>[] {
  const binaries = choice.sidechains ? [...coreBinaries, ...sidechainBinaries] : coreBinaries;
  return binaries.map((binary) => ({
    binary,
    deletions: [
      ...(choice.software ? [DeletionType.SOFTWARE] : []),
      ...(choice.data ? [DeletionType.DATA] : []),
      ...(choice.settings ? [DeletionType.SETTINGS] : []),
      ...(choice.logs ? [DeletionType.LOGS] : []),
      ...(choice.wallet && binary !== BinaryType.BITCOIND ? [DeletionType.WALLET] : []),
    ],
  }));
}

export type DeleteStatus = 'pending' | 'success' | 'error';
export type DeleteItem = { path: string; isDirectory: boolean; isWallet: boolean; status: DeleteStatus; error?: string };

export function resetTitle(complete: boolean, errorCount: number): string {
  if (!complete) {
    return 'Confirm Deletion';
  }
  return errorCount === 0 ? 'Reset Complete' : 'Reset Partially Complete';
}

export function resetStatusText(items: DeleteItem[], deleting: boolean, complete: boolean, current: number): string {
  const moved = items.some((i) => i.isWallet);
  if (deleting && !complete) {
    return `Deleting: ${current + 1} / ${items.length}`;
  }
  if (complete) {
    const ok = items.filter((i) => i.status === 'success').length;
    const failed = items.filter((i) => i.status === 'error').length;
    return `${moved ? 'Reset' : 'Deleted'} ${ok} items${failed > 0 ? `, ${failed} failed` : ''}`;
  }
  return `The following ${items.length} items will be ${moved ? 'deleted or moved' : 'deleted'}:`;
}

export function resetButtonLabel(items: DeleteItem[]): string {
  return `${items.some((i) => i.isWallet) ? 'Reset' : 'Delete'} ${items.length} Items`;
}

export function deleteBlockedReason(wallets: WalletMetadata[], wallet: WalletMetadata): string | null {
  if (!wallet.isStarter || wallets.length < 2) {
    return null;
  }
  return `${wallet.name} makes the sidechain starters. Delete the other wallets first.`;
}

export function deleteWalletSubtitle(name: string, amount: string | null): string {
  const leaves = 'The wallet leaves this computer. Its backup is the only way back.';
  return amount === null ? leaves : `${name} holds ${amount}. ${leaves}`;
}

/** "1 passkey" or "2 passkeys". */
export function passkeyCountText(count: number): string {
  return count === 1 ? '1 passkey' : `${count} passkeys`;
}

/** "Added 3 Dec 2026", with " · This session" for the passkey of this session. */
export function passkeySubtitle(added: Date, current: boolean): string {
  return `Added ${formatDate(added)}${current ? ' · This session' : ''}`;
}

export const lastPasskeyReason = 'Your account needs at least one passkey.';
