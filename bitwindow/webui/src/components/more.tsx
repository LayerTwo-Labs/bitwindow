'use client';

import { useQuery } from '@tanstack/react-query';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { type ReactNode, useCallback, useState } from 'react';
import { BottomSheet } from '@/components/bottom-sheet';
import { debugPath } from '@/components/debug-window';
import { CaretRightIcon, CheckIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { InlineError } from '@/components/ui';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { bitdrivePath } from '@/lib/bitdrive';
import { writeCheckPath } from '@/lib/checks';
import { learnPath } from '@/lib/learn';
import { useMiningKind } from '@/lib/mining-queries';
import { pageInMode, publicMode } from '@/lib/mode';
import { useBinaries, useNetwork, useSync } from '@/lib/queries';
import { useClient, useSignOut } from '@/lib/rpc';
import { networkSwapPath } from '@/lib/settings';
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

const groups: MenuGroup[] = ['Wallet', 'Node', 'Tools', 'BitWindow'];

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

const rowClass = 'flex min-h-[52px] items-center gap-3 bg-surface px-4 text-left text-[15px] font-medium';

function Group({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section aria-label={title} className="flex flex-col gap-2">
      <h2 className="text-[18px] font-semibold">{title}</h2>
      <div className="flex flex-col gap-px overflow-hidden rounded-[20px] bg-line">{children}</div>
    </section>
  );
}

function Chevron() {
  return <CaretRightIcon size={14} className="ml-auto shrink-0 text-ink-2" />;
}

function EntryRow({ entry, signOut }: { entry: MenuEntry; signOut: () => void }) {
  if (!entry.href) {
    return (
      <button type="button" className={rowClass} onClick={signOut}>
        {entry.label}
        <Chevron />
      </button>
    );
  }
  if (entry.external) {
    return (
      <a href={entry.href} target="_blank" rel="noopener noreferrer" className={rowClass}>
        {entry.label}
        <Chevron />
      </a>
    );
  }
  return (
    <Link href={entry.href} className={rowClass}>
      {entry.label}
      <Chevron />
    </Link>
  );
}

function NetworkSheet({ onClose }: { onClose: () => void }) {
  const router = useRouter();
  const conf = useClient(BitcoinConfService);
  const networks = useQuery({ queryKey: ['settings', 'networks'], queryFn: () => conf.listNetworks({}) });
  return (
    <BottomSheet title="Network" onClose={onClose}>
      {(close) => (
        <>
          {networks.error && <InlineError>{errorText(networks.error)}</InlineError>}
          {networks.data?.networks.map((n) => (
            <button
              key={n.id}
              type="button"
              aria-current={n.isCurrent ? 'true' : undefined}
              className="flex min-h-[52px] items-center gap-3 rounded-card px-3 text-left text-[15px] font-medium hover:bg-canvas"
              onClick={() => {
                close();
                if (!n.isCurrent) {
                  router.push(networkSwapPath(n.id));
                }
              }}
            >
              <span className="min-w-0 flex-1 truncate">{n.displayName}</span>
              {n.isCurrent && <CheckIcon size={16} className="shrink-0 text-accent" />}
            </button>
          ))}
        </>
      )}
    </BottomSheet>
  );
}

/** Every item of the gear menu and the network facts, as a list. The network row opens the network choice. */
export function MorePage() {
  const facts = useNetworkFacts().filter((f) => f.label !== 'Network');
  const network = useNetwork();
  const signOut = useSignOut();
  const entries = useMenuEntries();
  const [sheet, setSheet] = useState(false);
  const closeSheet = useCallback(() => setSheet(false), []);
  return (
    <div className="flex flex-col gap-5 pt-2">
      <h1 className="text-[28px] font-semibold">More</h1>
      <Group title="Network">
        {publicMode ? (
          <div className={rowClass}>
            Network
            <span className="ml-auto truncate font-normal text-ink-2">{network.name || '…'}</span>
          </div>
        ) : (
          <button type="button" className={rowClass} onClick={() => setSheet(true)}>
            Network
            <span className="ml-auto truncate font-normal text-ink-2">{network.name || '…'}</span>
            <CaretRightIcon size={14} className="shrink-0 text-ink-2" />
          </button>
        )}
        {facts.map((f) => (
          <div key={f.label} className={rowClass}>
            {f.label}
            <span className="ml-auto min-w-0 font-normal [overflow-wrap:anywhere] text-ink-2">{f.value}</span>
          </div>
        ))}
      </Group>
      {sheet && <NetworkSheet onClose={closeSheet} />}
      {groups
        .filter((g) => entries.some((e) => e.group === g))
        .map((g) => (
        <Group key={g} title={g}>
          {entries
            .filter((e) => e.group === g)
            .map((e) => (
              <EntryRow key={e.label} entry={e} signOut={() => void signOut().catch(() => {})} />
            ))}
        </Group>
        ))}
    </div>
  );
}
