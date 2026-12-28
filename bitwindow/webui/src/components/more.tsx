'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { debugPath } from '@/components/debug-window';
import { errorText } from '@/components/l1-overview';
import type { ModernIconName } from '@/components/modern/icon';
import { ToolPage } from '@/components/modern/page';
import { Card, CardError, Row, RowGrid } from '@/components/modern/parts';
import { bitdrivePath } from '@/lib/bitdrive';
import { writeCheckPath } from '@/lib/checks';
import { learnPath } from '@/lib/learn';
import { useMiningKind } from '@/lib/mining-queries';
import { pageInMode, publicMode } from '@/lib/mode';
import { useBinaries, useNetwork, useSync } from '@/lib/queries';
import { useSignOut } from '@/lib/rpc';
import { chainTitle, sidechainBinaries, sidechainName } from '@/lib/sidechains';
import { timestampFilePath } from '@/lib/timestamps';

export const telegramUrl = 'https://t.me/DcInsiders';

type MenuGroup = 'Wallet' | 'Node' | 'Tools' | 'BitWindow';

/** An item of the gear menu and the More page. An item with no href signs out. */
export type MenuEntry = { label: string; group: MenuGroup; href?: string; external?: boolean };

export const menuEntries: MenuEntry[] = [
  { label: 'Address Book', group: 'Wallet', href: '/address-book' },
  { label: 'Deniability', group: 'Wallet', href: '/deniability' },
  { label: 'Multisig Lounge', group: 'Wallet', href: '/multisig' },
  { label: 'Transaction Censorship', group: 'Wallet', href: '/censorship' },
  { label: 'Write a Check', group: 'Wallet', href: writeCheckPath },
  { label: 'Consolidate', group: 'Wallet', href: '/consolidate' },
  { label: 'PSBT Signer', group: 'Wallet', href: '/psbt-signer' },
  { label: 'M4 Explorer', group: 'Wallet', href: '/sidechains/withdrawal-admin' },
  { label: 'Timestamp File(s)', group: 'Wallet', href: timestampFilePath },
  { label: 'OP_RETURN Graffiti', group: 'Tools', href: '/graffiti' },
  { label: 'BitDrive', group: 'Tools', href: bitdrivePath },
  { label: 'Sign / Verify Message', group: 'Tools', href: '/message-signer' },
  { label: 'Chain Merchants', group: 'Tools', href: '/merchants' },
  { label: 'Hash Calculator', group: 'Tools', href: '/hash-calculator' },
  { label: 'Converter', group: 'Tools', href: '/converter' },
  { label: 'Learn', group: 'Tools', href: learnPath },
  { label: 'HD Wallet Explorer', group: 'Wallet', href: '/hd-wallet' },
  { label: 'UTXOs', group: 'Wallet', href: '/utxos' },
  { label: 'Network', group: 'Node', href: '/network' },
  { label: 'Block Explorer', group: 'Node', href: '/explorer' },
  { label: 'Mining', group: 'Node', href: '/mining' },
  { label: 'Pools', group: 'Node', href: '/pools' },
  { label: 'Logs', group: 'Node', href: '/logs' },
  { label: 'Console', group: 'Node', href: '/console' },
  { label: 'Debug Window', group: 'Tools', href: debugPath },
  { label: 'Settings', group: 'BitWindow', href: '/settings' },
  { label: 'Telegram', group: 'BitWindow', href: telegramUrl, external: true },
  { label: 'Sign out', group: 'BitWindow' },
];

/** The menu entries of this mode. Mining shows only on a network that can mine. Public mode has no sign out. */
export function useMenuEntries(): MenuEntry[] {
  const mining = useMiningKind() != null;
  return menuEntries.filter(
    (e) =>
      (e.href === undefined ? !publicMode : e.external || pageInMode(e.href.split('?')[0])) &&
      (e.href !== '/mining' || mining),
  );
}

type Sync = { blocks: number; headers: number; error: string };

function height(s?: Sync): string {
  if (!s) {
    return '…';
  }
  if (s.error) {
    return s.error;
  }
  return s.headers > s.blocks ? `${s.blocks} of ${s.headers}` : `${s.blocks}`;
}

/** The enforcer height as a difference to the L1 blocks, so the L1 height shows one time. */
export function enforcerHeight(s?: Sync, l1?: Sync): string {
  if (!s) {
    return '…';
  }
  if (s.error) {
    return s.error;
  }
  if (!l1 || l1.error) {
    return `${s.blocks}`;
  }
  const behind = l1.blocks - s.blocks;
  if (behind <= 0) {
    return 'Synced';
  }
  return `${behind} ${behind === 1 ? 'block' : 'blocks'} behind`;
}

/** The network name and the block heights of L1, the enforcer and each running sidechain. */
export function useNetworkFacts(): { label: string; value: string }[] {
  const network = useNetwork();
  const status = useSync().data;
  const running = sidechainBinaries(useBinaries().data ?? []).filter((b) => b.connected);
  return [
    { label: 'Network', value: network.name || '…' },
    { label: 'L1 blocks', value: height(status?.mainchain) },
    { label: 'Enforcer blocks', value: enforcerHeight(status?.enforcer, status?.mainchain) },
    ...running.map((b) => {
      const s = status?.sidechains.find((c) => sidechainName(c.type) === b.name)?.sync;
      return { label: `${chainTitle(b)} blocks`, value: s ? (s.error ? s.error : `${s.blocks}`) : '…' };
    }),
  ];
}

export const documentationUrl = 'https://drivechain.info';
export const reportIssueUrl = 'https://github.com/LayerTwo-Labs/drivechain-frontends/issues';

/** One tool of the More page: a page of this app, or a web page in a new tab. */
export type MoreItem = { label: string; icon: ModernIconName } & ({ href: string } | { url: string });

/** The groups of the More page, in order, with the tools that the web app has. */
export const moreGroups: { title: string; items: MoreItem[] }[] = [
  {
    title: 'Wallet',
    items: [
      { label: 'UTXOs', icon: 'coins', href: '/utxos' },
      { label: 'Address Book', icon: 'atSign', href: '/address-book' },
      { label: 'Checks', icon: 'clipboardPaste', href: '/checks' },
      { label: 'Deniability', icon: 'eyeOff', href: '/deniability' },
      { label: 'Consolidate', icon: 'layers', href: '/consolidate' },
      { label: 'Multisig Lounge', icon: 'shield', href: '/multisig' },
      { label: 'PSBT Signer', icon: 'iconPen', href: '/psbt-signer' },
      { label: 'Transaction Censorship', icon: 'eye', href: '/censorship' },
      { label: 'Chain Merchants', icon: 'landmark', href: '/merchants' },
    ],
  },
  {
    title: 'Use Bitcoin',
    items: [
      { label: 'Timestamps', icon: 'clock', href: '/timestamps' },
      { label: 'BitDrive', icon: 'folder', href: bitdrivePath },
      { label: 'OP_RETURN Graffiti', icon: 'messageCircle', href: '/graffiti' },
      { label: 'Sign / Verify Message', icon: 'iconPen', href: '/message-signer' },
    ],
  },
  {
    title: 'Tools',
    items: [
      { label: 'Block Explorer', icon: 'search', href: '/explorer' },
      { label: 'Console', icon: 'iconTerminal', href: '/console' },
      { label: 'HD Wallet Explorer', icon: 'wallet', href: '/hd-wallet' },
      { label: 'Hash Calculator', icon: 'copy', href: '/hash-calculator' },
      { label: 'Converter', icon: 'arrowRightLeft', href: '/converter' },
      { label: 'Mining', icon: 'pickaxe', href: '/mining' },
      { label: 'Mining Pools', icon: 'boxes', href: '/pools' },
      { label: 'Network Statistics', icon: 'iconNetwork', href: '/network' },
      { label: 'Debug Window', icon: 'bug', href: debugPath },
      { label: 'View Logs', icon: 'menu', href: '/logs' },
    ],
  },
  {
    title: 'Help',
    items: [
      { label: 'Learn', icon: 'bookOpen', href: learnPath },
      { label: 'Documentation', icon: 'fileText', url: documentationUrl },
      { label: 'Report Issue', icon: 'triangleAlert', url: reportIssueUrl },
      { label: 'Telegram', icon: 'telegram', url: telegramUrl },
    ],
  },
];

/** True when the tool shows in this mode. Mining shows only on a network that can mine. */
function shows(item: MoreItem, mining: boolean): boolean {
  if (!('href' in item)) {
    return true;
  }
  return pageInMode(item.href.split('?')[0]) && (item.href !== '/mining' || mining);
}

/** Every tool of L1, in groups, under the title More. */
export function MorePage() {
  const router = useRouter();
  const signOut = useSignOut();
  const mining = useMiningKind() != null;
  const [signOutError, setSignOutError] = useState<string | null>(null);
  const open = (item: MoreItem) => {
    if ('href' in item) {
      router.push(item.href);
    } else {
      window.open(item.url, '_blank', 'noopener,noreferrer');
    }
  };
  const leave = async () => {
    setSignOutError(null);
    try {
      await signOut();
    } catch (err) {
      setSignOutError(`Could not sign out: ${errorText(err)}`);
    }
  };
  const groups = moreGroups
    .map((g) => ({ ...g, items: g.items.filter((item) => shows(item, mining)) }))
    .filter((g) => g.items.length > 0);
  return (
    <ToolPage title="More" back={false}>
      {groups.map((g) => (
        <section key={g.title} aria-label={g.title}>
          <Card title={g.title}>
            <RowGrid>
              {g.items.map((item) => (
                <Row key={item.label} icon={item.icon} title={item.label} onClick={() => open(item)} />
              ))}
            </RowGrid>
          </Card>
        </section>
      ))}
      <section aria-label="BitWindow">
        <Card title="BitWindow">
          <RowGrid>
            <Row icon="settings" title="Settings" onClick={() => router.push('/settings')} />
            {!publicMode && <Row icon="x" title="Sign out" onClick={() => void leave()} />}
          </RowGrid>
          <CardError error={signOutError} />
        </Card>
      </section>
    </ToolPage>
  );
}
