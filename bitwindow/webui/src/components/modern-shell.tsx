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
import { errorText } from '@/components/l1-overview';
import { NewBlockButton } from '@/components/mining-regtest';
import { useMenuEntries, useNetworkFacts } from '@/components/more';
import { NotificationBell } from '@/components/notifications';
import { Button, cx, StatusDot } from '@/components/ui';
import { type BinaryStatusMsg, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import type { Tone } from '@/lib/l1';
import { walletPath } from '@/lib/l1';
import { pageInMode, publicMode } from '@/lib/mode';
import { chainPages, drivechainPath, type NavPlace, type SearchEntry, type ShellPage, searchPages } from '@/lib/nav';
import { usePrice } from '@/lib/overview-queries';
import { otherChainRow } from '@/lib/phone-shell';
import { barPrice } from '@/lib/price';
import { useDownloadsStream, useNetwork, useSlots } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import {
  binaryTypeOf,
  chainPath,
  chainTitle,
  type DownloadProgress,
  l1Connected,
  nodeStatus as chainNodeStatus,
  railChains,
} from '@/lib/sidechains';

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
  return (
    <Link
      href={href}
      title={title}
      aria-current={selected && !muted ? 'true' : undefined}
      className={cx(
        'flex h-12 items-center gap-3 rounded-control text-[16px]',
        selected ? 'font-semibold text-ink' : 'text-ink-2 hover:text-ink',
      )}
    >
      {tile}
      <span className="truncate">{label}</span>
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
}: {
  place: NavPlace;
  binaries: BinaryStatusMsg[] | null;
  sidechains: boolean;
}) {
  const network = useNetwork();
  const slots = useSlots().data;
  const { yours, others } = railChains(binaries, place.chain, slots ? new Set(slots.keys()) : null);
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
      className="flex w-[232px] shrink-0 flex-col overflow-y-auto border-r border-sunken bg-canvas px-3 py-4"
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

/** The search of pages and chains. Enter opens the first hit. */
export function SearchDialog({ entries, onClose }: { entries: SearchEntry[]; onClose: () => void }) {
  const router = useRouter();
  const [text, setText] = useState('');
  const hits = searchPages(entries, text);
  const open = (href: string) => {
    onClose();
    router.push(href);
  };
  return (
    <Dialog
      title="Search"
      onClose={onClose}
      onSubmit={() => {
        if (hits[0]) {
          open(hits[0].href);
        }
      }}
      className="w-[min(560px,calc(100vw-32px))]"
    >
      <div className="flex h-11 items-center gap-3 rounded-full bg-sunken px-4">
        <SearchIcon size={16} className="shrink-0 text-ink-2" />
        <input
          autoFocus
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
              onClick={() => open(h.href)}
            >
              {h.label}
              <CaretRightIcon size={14} className="text-ink-2" />
            </button>
          </li>
        ))}
      </ul>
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

/** The USD price of the coin, such as "ECX $18.21". Null while no price is known. */
function usePriceText(): string | null {
  const { price, symbol } = usePrice();
  return barPrice(price, symbol);
}

/** The facts of the node: its state, the network, the block heights, the price and the regtest miner. */
export function NodeFacts({ state }: { state: NodeState }) {
  const facts = useNetworkFacts();
  const price = usePriceText();
  return (
    <div className="flex flex-col gap-2 text-[14px]">
      <div className="flex items-center gap-2">
        <StatusDot tone={state.tone} />
        <span className="font-semibold">{state.text}</span>
      </div>
      {facts.map((f) => (
        <div key={f.label} className="flex justify-between gap-6">
          <span className="text-ink-2">{f.label}</span>
          <span className="text-right [overflow-wrap:anywhere]">{f.value}</span>
        </div>
      ))}
      {price && (
        <div className="flex justify-between gap-6">
          <span className="text-ink-2">Price</span>
          <span>{price}</span>
        </div>
      )}
      <div className="flex justify-end empty:hidden">
        <NewBlockButton />
      </div>
    </div>
  );
}

/** The state of the node as a pill. A click opens the node facts. */
function NodePill({ state }: { state: NodeState }) {
  const [open, setOpen] = useState(false);
  return (
    <div className="relative min-w-0">
      <button
        type="button"
        aria-label="Node"
        aria-expanded={open}
        title={state.text}
        className="flex h-11 max-w-[220px] items-center gap-2 rounded-full bg-surface px-4 text-[16px]"
        onClick={() => setOpen(!open)}
      >
        <StatusDot tone={state.tone} />
        <span className="truncate">{state.text}</span>
      </button>
      {open && (
        <>
          <button
            type="button"
            aria-label="Close node panel"
            className="fixed inset-0 z-20 cursor-default"
            onClick={() => setOpen(false)}
          />
          <div
            role="dialog"
            aria-label="Node"
            className="absolute top-full right-0 z-30 mt-2 w-[300px] rounded-[20px] bg-surface p-5 shadow-[0_6px_24px_rgba(0,0,0,0.10)]"
          >
            <NodeFacts state={state} />
          </div>
        </>
      )}
    </div>
  );
}

/** The bar over a desktop page: Search at the left, the node, notifications, settings and the wallet at the right. */
export function TopBar({ state, wallet, onSearch }: { state: NodeState; wallet: ReactNode; onSearch: () => void }) {
  const router = useRouter();
  return (
    <header className="flex h-[76px] shrink-0 items-center gap-4 px-6">
      <div className="flex min-w-0 flex-1">
        <SearchField onClick={onSearch} />
      </div>
      <div className="flex min-w-0 shrink-0 items-center gap-2">
        <NodePill state={state} />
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

/** The avatar of a wallet with no picture: a wallet icon on the accent colour. */
export function PlainWalletAvatar({ size }: { size: number }) {
  return (
    <span
      aria-hidden="true"
      style={{ width: size, height: size }}
      className="flex shrink-0 items-center justify-center rounded-full bg-accent text-surface"
    >
      <WalletIcon size={size / 2} />
    </span>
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
      className={cx(tabClass, active ? 'bg-canvas font-semibold' : 'font-medium')}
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
        <L1Tile selected tone={null} />
      ) : (
        <ChainTile selected icon={<ChainIcon name={place.chain} size={18} />} />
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
  onClick,
}: {
  href?: string;
  leading: ReactNode;
  title: string;
  subtitle?: string;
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
        <span className={cx('truncate text-[16px]', selected && 'font-semibold', muted && 'text-ink-2')}>{title}</span>
        {subtitle && <span className="truncate text-[14px] text-ink-2">{subtitle}</span>}
      </span>
      {trailing}
      {chevron && <CaretRightIcon size={14} className="shrink-0 text-ink-2" />}
      {!chevron && !trailing && <span className="flex w-7 justify-end">{selected && <CheckIcon size={14} />}</span>}
    </>
  );
  const className = 'flex min-h-[54px] shrink-0 items-center gap-3 rounded-[12px] text-left';
  if (href) {
    return (
      <Link href={href} aria-current={selected ? 'page' : undefined} className={className} onClick={onClick}>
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

function OtherChainRow({ binary, download }: { binary: BinaryStatusMsg; download?: DownloadProgress }) {
  const orchestrator = useClient(OrchestratorService);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const { detail, action } = otherChainRow(binary, download);
  const run = async () => {
    setBusy(true);
    setError(null);
    try {
      if (action === 'download') {
        await orchestrator.downloadBinary({ name: binary.name });
      } else {
        await orchestrator.startBinary({ name: binary.name, forceBackend: binary.chainLayer === 2 });
      }
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };
  const name = chainTitle(binary);
  return (
    <PickerRow
      leading={<ChainTile selected={false} icon={<ChainIcon name={binary.name} size={18} className="text-ink-2" />} />}
      title={name}
      subtitle={error ?? detail}
      muted
      trailing={
        action ? (
          <Button
            variant="secondary"
            className="h-8 shrink-0 px-3"
            busy={busy}
            aria-label={`${action === 'download' ? 'Download' : 'Start'} ${name}`}
            onClick={() => void run()}
          >
            {action === 'download' ? 'Download' : 'Start'}
          </Button>
        ) : (
          <span className="w-7" />
        )
      }
    />
  );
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
  const network = useNetwork();
  const downloads = useDownloadsStream();
  const slots = useSlots().data;
  const [node, setNode] = useState(false);
  const { yours, others } = railChains(binaries, place.chain, slots ? new Set(slots.keys()) : null);
  const download = (b: BinaryStatusMsg) => {
    const type = binaryTypeOf(b.name);
    return type === null ? undefined : downloads.get(type);
  };
  const closeNode = useCallback(() => setNode(false), []);
  if (node) {
    return (
      <BottomSheet title="Node" onClose={() => {
        closeNode();
        onClose();
      }}>
        {() => (
          <div className="px-3 pb-3">
            <NodeFacts state={state} />
          </div>
        )}
      </BottomSheet>
    );
  }
  return (
    <BottomSheet title="Chains" onClose={onClose}>
      {(close) => (
        <div className="flex flex-col px-2">
          <PickerRow
            href="/"
            leading={<L1Tile selected={place.chain === ''} tone={publicMode ? null : l1Connected(binaries) ? 'success' : 'warning'} />}
            title={network.ticker.name}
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
                subtitle={`Slot ${b.slot} · ${chainNodeStatus(b, undefined, download(b)).label}`}
                selected={b.name === place.chain}
                onClick={close}
              />
            ))}
          {sidechains && others.length > 0 && <SheetDivider />}
          {sidechains && others.map((b) => <OtherChainRow key={b.name} binary={b} download={download(b)} />)}
          <SheetDivider />
          <PickerRow
            leading={walletAvatar}
            title={walletName}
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
        <div className="flex flex-col px-2">
          {items.map((item) => (
            <button
              key={item.label}
              type="button"
              className="flex min-h-[52px] items-center justify-between gap-3 rounded-[12px] px-3 text-left text-[16px] hover:bg-canvas"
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
