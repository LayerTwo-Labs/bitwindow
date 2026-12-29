'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { type ReactNode, useCallback, useMemo, useState } from 'react';
import { BottomSheet } from '@/components/bottom-sheet';
import { ChainIcon, L1Icon } from '@/components/chain-icon';
import { Dialog } from '@/components/dialog';
import {
  ArrowsLeftRightIcon,
  CaretDownIcon,
  CaretRightIcon,
  CheckIcon,
  ClockIcon,
  DotsIcon,
  GearIcon,
  HouseIcon,
  SearchIcon,
  WalletIcon,
} from '@/components/icons';
import { PanelLayer } from '@/components/modern/layer';
import { useMenuEntries } from '@/components/more';
import { NodePanel } from '@/components/node-panel';
import { NotificationBell } from '@/components/notifications';
import { cx, StatusDot } from '@/components/ui';
import type { BinaryStatusMsg } from '@/gen/orchestrator/v1/orchestrator_pb';
import { addBalances, balanceNotes, type PendingWord, totalSats } from '@/lib/balance';
import type { Tone } from '@/lib/l1';
import { walletPath } from '@/lib/l1';
import { pageInMode, publicMode } from '@/lib/mode';
import { chainPages, drivechainPath, type NavPlace, type SearchEntry, type ShellPage, searchPages } from '@/lib/nav';
import { usePhone } from '@/lib/phone';
import { useNetwork, useSlots } from '@/lib/queries';
import {
  nodeStatus as chainNodeStatus,
  chainPath,
  chainTitle,
  l1Connected,
  railChains,
  railFilter,
} from '@/lib/sidechains';
import { useMoney } from '@/lib/unit';
import type { WalletBalance } from '@/lib/wallet/types';
import { useWalletBalance } from '@/lib/wallet-hooks';

const pageIcons: Record<ShellPage, typeof HouseIcon> = { home: HouseIcon, activity: ClockIcon, more: DotsIcon };

const l1Binaries = ['bitcoind', 'enforcer'];

export type NodeState = { tone: Tone; text: string };

/** The state of the node as one line: the binaries that do not answer, or "Synced". */
export function nodeState(binaries: BinaryStatusMsg[] | null, error: string | null): NodeState {
  if (error) {
    return { tone: 'error', text: error };
  }
  if (!binaries) {
    return { tone: 'warning', text: 'Reading binaries' };
  }
  const watched = (b: BinaryStatusMsg) =>
    l1Binaries.includes(b.name) || (b.chainLayer === 2 && (b.running || b.initializing));
  const down = binaries.filter((b) => watched(b) && !b.connected);
  if (down.length === 0) {
    return { tone: 'success', text: 'Synced' };
  }
  return { tone: 'warning', text: `Waiting for ${down.map((b) => b.displayName || b.name).join(', ')}` };
}

/** A 44 px round button on the page colour. */
export function RoundButton({
  label,
  onClick,
  size = 44,
  className,
  children,
}: {
  label: string;
  onClick: () => void;
  size?: number;
  className?: string;
  children: ReactNode;
}) {
  return (
    <button
      type="button"
      aria-label={label}
      title={label}
      style={{ width: size, height: size }}
      className={cx('flex shrink-0 items-center justify-center rounded-full bg-surface text-ink hover:bg-surface/80', className)}
      onClick={onClick}
    >
      {children}
    </button>
  );
}

/** A chain icon on a 40 px tile, with the state dot on its corner. */
export function ChainTile({ icon, selected, tone }: { icon: ReactNode; selected: boolean; tone?: Tone | null }) {
  return (
    <span
      className={cx(
        'relative flex h-10 w-10 shrink-0 items-center justify-center rounded-control',
        selected && 'border border-line bg-surface',
      )}
    >
      {icon}
      {tone && <StatusDot tone={tone} className="absolute top-1 right-1" />}
    </span>
  );
}

function L1Tile({ selected, tone }: { selected: boolean; tone: Tone | null }) {
  const network = useNetwork();
  return <ChainTile selected={selected} tone={tone} icon={<L1Icon symbol={network.ticker.symbol} size={18} />} />;
}

function chainTone(b: BinaryStatusMsg): Tone {
  return chainNodeStatus(b).tone;
}

function NavPageLink({ href, label, icon, selected }: { href: string; label: string; icon: ReactNode; selected: boolean }) {
  return (
    <Link
      href={href}
      aria-current={selected ? 'page' : undefined}
      className={cx(
        'ml-10 flex h-11 items-center gap-3.5 rounded-full px-3.5 text-[16px] text-ink',
        selected ? 'bg-surface font-semibold' : 'hover:bg-surface/60',
      )}
    >
      {icon}
      <span className="truncate">{label}</span>
    </Link>
  );
}

function NavChain({
  href,
  label,
  tile,
  selected,
  muted,
  title,
}: {
  href: string;
  label: string;
  tile: ReactNode;
  selected: boolean;
  muted?: boolean;
  title?: string;
}) {
  const body = (
    <>
      {tile}
      <span className="truncate">{label}</span>
    </>
  );
  if (selected && !muted) {
    return (
      <div title={title} aria-current="true" className="flex h-12 items-center gap-3 rounded-control text-[16px] font-semibold text-ink">
        {body}
      </div>
    );
  }
  return (
    <Link href={href} title={title} className="flex h-12 items-center gap-3 rounded-control text-[16px] text-ink-2 hover:text-ink">
      {body}
    </Link>
  );
}

function NavDivider() {
  return <div className="my-1.5 h-px bg-sunken" />;
}

/** The side nav of the desktop: L1 and its pages, Drivechain, then the sidechains of the network. */
export function SideNav({
  place,
  binaries,
  sidechains,
  locked = false,
}: {
  place: NavPlace;
  binaries: BinaryStatusMsg[] | null;
  sidechains: boolean;
  /** Greys the links and turns them off. */
  locked?: boolean;
}) {
  const network = useNetwork();
  const slots = useSlots().data;
  const { yours, others } = railChains(binaries, place.chain, railFilter(network.id, slots));
  const l1Open = place.chain === '' && !place.drivechain;
  const pages = (chain: string) =>
    chainPages(chain).map((p) => {
      const Icon = pageIcons[p.id];
      return (
        <NavPageLink
          key={p.id}
          href={p.href}
          label={p.label}
          icon={<Icon size={16} />}
          selected={p.id === place.page}
        />
      );
    });
  return (
    <nav
      aria-label="Chains"
      inert={locked}
      className={cx(
        'flex w-[232px] shrink-0 flex-col overflow-y-auto border-r border-sunken bg-canvas px-3 py-4',
        locked && '*:opacity-40',
      )}
    >
      <NavChain
        href="/"
        label={network.ticker.name}
        selected={l1Open}
        tile={<L1Tile selected={l1Open} tone={publicMode ? null : l1Connected(binaries) ? 'success' : 'warning'} />}
      />
      {l1Open && <div className="flex flex-col pb-2">{pages('')}</div>}
      {sidechains && (
        <>
          <NavDivider />
          <NavChain
            href={drivechainPath}
            label="Drivechain"
            selected={place.drivechain}
            tile={<ChainTile selected={place.drivechain} icon={<ArrowsLeftRightIcon size={18} />} />}
          />
          {yours.length > 0 && <NavDivider />}
          {yours.map((b) => (
            <div key={b.name} className="flex flex-col">
              <NavChain
                href={chainPath(b.name)}
                label={chainTitle(b)}
                title={chainNodeStatus(b).label}
                selected={place.chain === b.name}
                tile={
                  <ChainTile
                    selected={place.chain === b.name}
                    tone={chainTone(b)}
                    icon={<ChainIcon name={b.name} size={18} />}
                  />
                }
              />
              {place.chain === b.name && <div className="flex flex-col pb-2">{pages(b.name)}</div>}
            </div>
          ))}
          {others.length > 0 && <NavDivider />}
          {others.map((b) => (
            <NavChain
              key={b.name}
              href={drivechainPath}
              label={chainTitle(b)}
              muted
              selected={false}
              tile={<ChainTile selected={false} icon={<ChainIcon name={b.name} size={18} className="text-ink-2" />} />}
            />
          ))}
        </>
      )}
    </nav>
  );
}

/** The pages and chains that the search finds. */
export function useSearchEntries(binaries: BinaryStatusMsg[] | null, sidechains: boolean): SearchEntry[] {
  const menu = useMenuEntries();
  return useMemo(() => {
    const chains = sidechains ? railChains(binaries, '', null).yours : [];
    return [
      { label: 'Home', href: '/' },
      { label: 'Activity', href: walletPath },
      { label: 'Send', href: '/send' },
      { label: 'Receive', href: '/receive' },
      ...(sidechains ? [{ label: 'Drivechain', href: drivechainPath }] : []),
      ...chains.map((b) => ({ label: chainTitle(b), href: chainPath(b.name) })),
      ...menu.filter((e) => e.href && !e.external).map((e) => ({ label: e.label, href: e.href as string })),
      { label: 'More', href: '/more' },
    ].filter((e) => pageInMode(e.href.split('?')[0]));
  }, [binaries, sidechains, menu]);
}

/** The search of pages and chains. Enter opens the first hit. A phone shows it in a bottom sheet. */
export function SearchDialog({ entries, onClose }: { entries: SearchEntry[]; onClose: () => void }) {
  const router = useRouter();
  const phone = usePhone();
  const [text, setText] = useState('');
  const hits = searchPages(entries, text);
  const open = (close: () => void, href: string) => {
    close();
    router.push(href);
  };
  const body = (close: () => void) => (
    <>
      <div className="flex h-11 items-center gap-3 rounded-full bg-sunken px-4">
        <SearchIcon size={16} className="shrink-0 text-ink-2" />
        <input
          ref={(input) => input?.focus()}
          aria-label="Search pages"
          placeholder="Search"
          className="min-w-0 flex-1 bg-transparent text-[16px] outline-none"
          value={text}
          onChange={(e) => setText(e.target.value)}
        />
      </div>
      <ul aria-label="Results" className="mt-2 flex max-h-[50vh] flex-col overflow-y-auto">
        {hits.length === 0 && <li className="px-3 py-3 text-[14px] text-ink-2">No page matches</li>}
        {hits.map((h) => (
          <li key={h.href}>
            <button
              type="button"
              className="flex h-11 w-full items-center justify-between rounded-control px-3 text-left text-[16px] hover:bg-canvas"
              onClick={() => open(close, h.href)}
            >
              {h.label}
              <CaretRightIcon size={14} className="text-ink-2" />
            </button>
          </li>
        ))}
      </ul>
    </>
  );
  const submit = (close: () => void) => {
    if (hits[0]) {
      open(close, hits[0].href);
    }
  };
  if (phone) {
    return (
      <BottomSheet title="Search" onClose={onClose}>
        {(close) => (
          <form
            className="flex flex-col"
            onSubmit={(e) => {
              e.preventDefault();
              submit(close);
            }}
          >
            {body(close)}
          </form>
        )}
      </BottomSheet>
    );
  }
  return (
    <Dialog title="Search" onClose={onClose} onSubmit={() => submit(onClose)} className="w-[min(560px,calc(100vw-32px))]">
      {body(onClose)}
    </Dialog>
  );
}

/** The search field of the top bar. */
function SearchField({ onClick }: { onClick: () => void }) {
  return (
    <button
      type="button"
      aria-label="Search"
      className="flex h-11 w-full max-w-[360px] items-center gap-3 rounded-full bg-surface px-[18px] text-[16px] text-ink-2"
      onClick={onClick}
    >
      <SearchIcon size={16} />
      Search
    </button>
  );
}

/** The state of the node as a pill. A click opens or closes the node panel at the right of the page. */
function NodePill({ state, open, onClick }: { state: NodeState; open: boolean; onClick: () => void }) {
  return (
    <button
      type="button"
      aria-label="Node"
      aria-expanded={open}
      title={state.text}
      className="flex h-11 max-w-[220px] min-w-0 items-center gap-2 rounded-full bg-surface px-4 text-[16px]"
      onClick={onClick}
    >
      <StatusDot tone={state.tone} />
      <span className="truncate">{state.text}</span>
    </button>
  );
}

/** The node panel in the column at the right of a desktop page. */
export function NodeColumn({ onClose }: { onClose: () => void }) {
  return (
    <aside
      aria-label="Node panel"
      className="flex max-h-full w-[calc(clamp(384px,calc((100%-40px)/3),480px)+24px)] shrink-0 flex-col self-start pr-6 pb-6"
    >
      <NodePanel onClose={onClose} />
    </aside>
  );
}

/** The bar over a desktop page: Search at the left, the node, notifications, settings and the wallet at the right. */
export function TopBar({
  locked = false,
  state,
  wallet,
  nodeOpen,
  onNode,
  onSearch,
}: {
  /** Greys the bar and turns it off. */
  locked?: boolean;
  state: NodeState;
  wallet: ReactNode;
  nodeOpen: boolean;
  onNode: () => void;
  onSearch: () => void;
}) {
  const router = useRouter();
  return (
    <header inert={locked} className={cx('flex h-[76px] shrink-0 items-center gap-4 px-6', locked && 'opacity-40')}>
      <div className="flex min-w-0 flex-1">
        <SearchField onClick={onSearch} />
      </div>
      <div className="flex min-w-0 shrink-0 items-center gap-2">
        <NodePill state={state} open={nodeOpen} onClick={onNode} />
        {!publicMode && <NotificationBell />}
        <RoundButton label="Settings" onClick={() => router.push('/settings')}>
          <GearIcon size={18} />
        </RoundButton>
        <div className="ml-2 min-w-0 max-w-[220px]">{wallet}</div>
      </div>
    </header>
  );
}

/** The closed wallet picker: the picture, the name and a chevron. */
export function WalletTrigger({ name, avatar, onClick }: { name: string; avatar: ReactNode; onClick: () => void }) {
  return (
    <button
      type="button"
      aria-label="Wallets"
      className="flex h-11 min-w-0 items-center gap-2.5 text-[16px] font-semibold"
      onClick={onClick}
    >
      {avatar}
      <span className="truncate">{name}</span>
      <CaretDownIcon size={12} className="shrink-0" />
    </button>
  );
}

const tabClass =
  'flex h-[52px] min-w-0 flex-1 flex-col items-center justify-center gap-1 rounded-[26px] text-[11px] text-ink';
const floating = 'bg-surface shadow-[0_6px_24px_rgba(0,0,0,0.10)]';

/** The floating tab bar of a phone, with Search as a round button at its right. */
export function TabBar({
  place,
  sidechains,
  onSearch,
}: {
  place: NavPlace;
  sidechains: boolean;
  onSearch: () => void;
}) {
  const pages = chainPages(place.chain);
  const tab = (id: string, label: string, href: string, Icon: typeof HouseIcon, active: boolean) => (
    <Link
      key={id}
      href={href}
      aria-current={active ? 'page' : undefined}
      className={cx(tabClass, active && 'bg-canvas font-semibold')}
    >
      <Icon size={20} />
      <span className="truncate px-0.5">{label}</span>
    </Link>
  );
  const home = pages.find((p) => p.id === 'home');
  const rest = pages.filter((p) => p.id !== 'home');
  return (
    <div className="flex shrink-0 gap-2.5 px-5 pt-2 pb-[max(12px,env(safe-area-inset-bottom))]">
      <nav aria-label="Tabs" className={cx('flex h-[60px] min-w-0 flex-1 items-center rounded-full p-1', floating)}>
        {home && tab(home.id, home.label, home.href, pageIcons.home, !place.drivechain && place.page === 'home')}
        {rest
          .filter((p) => p.id === 'activity')
          .map((p) => tab(p.id, p.label, p.href, pageIcons.activity, !place.drivechain && place.page === p.id))}
        {sidechains && tab('drivechain', 'Drivechain', drivechainPath, ArrowsLeftRightIcon, place.drivechain)}
        {rest
          .filter((p) => p.id === 'more')
          .map((p) => tab(p.id, p.label, p.href, pageIcons.more, !place.drivechain && place.page === p.id))}
      </nav>
      <button
        type="button"
        aria-label="Search"
        className={cx('flex h-[60px] w-[60px] shrink-0 items-center justify-center rounded-full text-ink', floating)}
        onClick={onSearch}
      >
        <SearchIcon size={20} />
      </button>
    </div>
  );
}

/** The chain picker of the phone header: the tile and name of the open chain, with the wallet under it. */
export function ChainPickerButton({
  place,
  binaries,
  walletName,
  onClick,
}: {
  place: NavPlace;
  binaries: BinaryStatusMsg[] | null;
  walletName: string;
  onClick: () => void;
}) {
  const network = useNetwork();
  const binary = binaries?.find((b) => b.name === place.chain);
  const name = place.chain === '' ? network.ticker.name : binary ? chainTitle(binary) : place.chain;
  return (
    <button type="button" aria-label="Chains" className="flex min-w-0 items-center gap-2.5 text-left" onClick={onClick}>
      {place.chain === '' ? (
        <L1Tile selected tone={publicMode ? null : l1Connected(binaries) ? 'success' : 'warning'} />
      ) : (
        <ChainTile selected tone={binary ? chainTone(binary) : null} icon={<ChainIcon name={place.chain} size={18} />} />
      )}
      <span className="flex min-w-0 flex-col">
        <span className="flex items-center gap-2 text-[16px] font-semibold">
          <span className="truncate">{name}</span>
          <CaretDownIcon size={11} className="shrink-0" />
        </span>
        <span className="truncate text-[13px] text-ink-2">{walletName}</span>
      </span>
    </button>
  );
}

function PickerRow({
  href,
  leading,
  title,
  subtitle,
  selected,
  muted,
  chevron,
  trailing,
  value,
  onClick,
}: {
  href?: string;
  leading: ReactNode;
  title: string;
  subtitle?: string;
  /** Shows at the right of the title, such as a balance. */
  value?: string | null;
  selected?: boolean;
  muted?: boolean;
  chevron?: boolean;
  trailing?: ReactNode;
  onClick?: () => void;
}) {
  const body = (
    <>
      <span className="flex w-10 shrink-0 justify-center">{leading}</span>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="flex flex-wrap items-center justify-between gap-x-3">
          <span className={cx('truncate text-[16px]', selected && 'font-semibold', muted && 'text-ink-2')}>{title}</span>
          {value && <span className="truncate text-[16px]">{value}</span>}
        </span>
        {subtitle && <span className="truncate text-[14px] text-ink-2">{subtitle}</span>}
      </span>
      {trailing}
      {chevron && <CaretRightIcon size={14} className="shrink-0 text-ink-2" />}
      {!chevron && !trailing && <span className="flex w-7 justify-end">{selected && <CheckIcon size={14} />}</span>}
    </>
  );
  const className = 'flex min-h-[54px] shrink-0 items-center gap-3 rounded-[12px] text-left';
  if (href && selected) {
    return (
      <div aria-current="true" className={className}>
        {body}
      </div>
    );
  }
  if (href) {
    return (
      <Link href={href} className={className} onClick={onClick}>
        {body}
      </Link>
    );
  }
  if (onClick) {
    return (
      <button type="button" className={className} onClick={onClick}>
        {body}
      </button>
    );
  }
  return <div className={className}>{body}</div>;
}

function SheetDivider() {
  return <div className="my-2 h-px shrink-0 bg-sunken" />;
}

/** The phone chain picker: every chain, then the wallet and the node. */
export function ChainPickerSheet({
  place,
  binaries,
  sidechains,
  walletName,
  walletAvatar,
  state,
  onWallet,
  onClose,
}: {
  place: NavPlace;
  binaries: BinaryStatusMsg[] | null;
  sidechains: boolean;
  walletName: string;
  walletAvatar: ReactNode;
  state: NodeState;
  onWallet: () => void;
  onClose: () => void;
}) {
  const money = useMoney();
  const network = useNetwork();
  const slots = useSlots().data;
  const l1 = useWalletBalance('l1');
  const thunder = useWalletBalance('thunder');
  const [node, setNode] = useState(false);
  const { yours, others } = railChains(binaries, place.chain, railFilter(network.id, slots));
  const balanceText = (b: WalletBalance | undefined) => (b ? money.bare(totalSats(b)) : null);
  const notesText = (b: WalletBalance | undefined, pending: PendingWord) =>
    b ? balanceNotes(b, money.coin, pending).join('  ·  ') || undefined : undefined;
  const all = l1.data && (thunder.data || thunder.error) ? addBalances([l1.data, ...(thunder.data ? [thunder.data] : [])]) : null;
  const closeNode = useCallback(() => setNode(false), []);
  if (node) {
    return (
      <PanelLayer>
        <NodePanel
          onClose={() => {
            closeNode();
            onClose();
          }}
        />
      </PanelLayer>
    );
  }
  return (
    <BottomSheet title="Chains" panelHead={false} onClose={onClose}>
      {(close) => (
        <div className="flex flex-col">
          <PickerRow
            href="/"
            leading={<L1Tile selected={place.chain === ''} tone={publicMode ? null : l1Connected(binaries) ? 'success' : 'warning'} />}
            title={network.ticker.name}
            value={balanceText(l1.data)}
            subtitle={notesText(l1.data, 'unconfirmed')}
            selected={place.chain === '' && !place.drivechain}
            onClick={close}
          />
          {sidechains && yours.length > 0 && <SheetDivider />}
          {sidechains &&
            yours.map((b) => (
              <PickerRow
                key={b.name}
                href={chainPath(b.name)}
                leading={<ChainTile selected={b.name === place.chain} tone={chainTone(b)} icon={<ChainIcon name={b.name} size={18} />} />}
                title={chainTitle(b)}
                value={b.name === 'thunder' ? balanceText(thunder.data) : null}
                subtitle={b.name === 'thunder' ? notesText(thunder.data, 'pending') : undefined}
                selected={b.name === place.chain}
                onClick={close}
              />
            ))}
          {sidechains && others.length > 0 && <SheetDivider />}
          {sidechains &&
            others.map((b) => (
              <PickerRow
                key={b.name}
                href={chainPath(b.name)}
                leading={<ChainTile selected={false} icon={<ChainIcon name={b.name} size={18} className="text-ink-2" />} />}
                title={chainTitle(b)}
                muted
                onClick={close}
              />
            ))}
          <SheetDivider />
          <PickerRow
            leading={walletAvatar ?? <WalletIcon size={18} />}
            title={walletName}
            subtitle={all ? [money.coin(totalSats(all)), ...balanceNotes(all, money.coin, 'unconfirmed')].join('  ·  ') : undefined}
            chevron
            onClick={() => {
              close();
              onWallet();
            }}
          />
          <PickerRow
            leading={<StatusDot tone={state.tone} />}
            title="Node"
            subtitle={state.text}
            chevron
            onClick={() => setNode(true)}
          />
        </div>
      )}
    </BottomSheet>
  );
}

/** A list of actions in a phone sheet. */
export function ActionSheet({
  title,
  items,
  onClose,
}: {
  title: string;
  items: { label: string; checked?: boolean; onSelect: () => void }[];
  onClose: () => void;
}) {
  return (
    <BottomSheet title={title} onClose={onClose}>
      {(close) => (
        <div className="flex flex-col">
          {items.map((item) => (
            <button
              key={item.label}
              type="button"
              className="flex min-h-[52px] items-center justify-between gap-3 rounded-[12px] text-left text-[16px] hover:bg-canvas"
              onClick={() => {
                close();
                item.onSelect();
              }}
            >
              {item.label}
              {item.checked && <CheckIcon size={14} />}
            </button>
          ))}
        </div>
      )}
    </BottomSheet>
  );
}
