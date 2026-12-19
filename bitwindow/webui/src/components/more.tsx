'use client';

import Link from 'next/link';
import type { ReactNode } from 'react';
import { debugPath } from '@/components/debug-window';
import { CaretRightIcon } from '@/components/icons';
import { bitdrivePath } from '@/lib/bitdrive';
import { writeCheckPath } from '@/lib/checks';
import { learnPath } from '@/lib/learn';
import { useBinaries, useNetwork, useSync } from '@/lib/queries';
import { useSignOut } from '@/lib/rpc';
import { chainTitle, sidechainBinaries, sidechainName } from '@/lib/sidechains';
import { timestampFilePath } from '@/lib/timestamps';

export const telegramUrl = 'https://t.me/DcInsiders';

type MenuGroup = 'Wallet' | 'Tools' | 'BitWindow';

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
  { label: 'Debug Window', group: 'Tools', href: debugPath },
  { label: 'Settings', group: 'BitWindow', href: '/settings' },
  { label: 'Telegram', group: 'BitWindow', href: telegramUrl, external: true },
  { label: 'Sign out', group: 'BitWindow' },
];

const groups: MenuGroup[] = ['Wallet', 'Tools', 'BitWindow'];

function height(s?: { blocks: number; headers: number; error: string }): string {
  if (!s) {
    return '…';
  }
  if (s.error) {
    return s.error;
  }
  return s.headers > s.blocks ? `${s.blocks} of ${s.headers}` : `${s.blocks}`;
}

/** The network name and the block heights of L1, the enforcer and each running sidechain. */
export function useNetworkFacts(): { label: string; value: string }[] {
  const network = useNetwork();
  const status = useSync().data;
  const running = sidechainBinaries(useBinaries().data ?? []).filter((b) => b.connected);
  return [
    { label: 'Network', value: network.name || '…' },
    { label: 'L1 blocks', value: height(status?.mainchain) },
    { label: 'Enforcer blocks', value: height(status?.enforcer) },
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

/** Every item of the gear menu and the network facts, as a list. */
export function MorePage() {
  const facts = useNetworkFacts();
  const signOut = useSignOut();
  return (
    <div className="flex flex-col gap-5 px-2 pt-2">
      <h1 className="text-[28px] font-semibold">More</h1>
      <Group title="Network">
        {facts.map((f) => (
          <div key={f.label} className={rowClass}>
            {f.label}
            <span className="ml-auto truncate font-normal text-ink-2">{f.value}</span>
          </div>
        ))}
      </Group>
      {groups.map((g) => (
        <Group key={g} title={g}>
          {menuEntries
            .filter((e) => e.group === g)
            .map((e) => (
              <EntryRow key={e.label} entry={e} signOut={() => void signOut().catch(() => {})} />
            ))}
        </Group>
      ))}
    </div>
  );
}
