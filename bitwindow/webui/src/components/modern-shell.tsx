import { useQueries } from '@tanstack/react-query';
import { type ReactNode, useCallback, useMemo, useState } from 'react';
import { BottomSheet } from '@/components/bottom-sheet';
import { ChainIcon, L1Icon } from '@/components/chain-icon';
import { Dialog } from '@/components/dialog';
import {
  ArrowSquareOutIcon,
  ArrowsLeftRightIcon,
  CaretDownIcon,
  CaretRightIcon,
  CheckIcon,
  ClockIcon,
  DotsIcon,
  GearIcon,
  HouseIcon,
  SearchIcon,
  SunIcon,
} from '@/components/icons';
import { PanelLayer } from '@/components/modern/layer';
import { useMenuEntries } from '@/components/more';
import { NodePanel } from '@/components/node-panel';
import { NotificationBell } from '@/components/notifications';
import { trendStroke, usePriceHistory } from '@/components/price-page';
import { WalletAvatar } from '@/components/settings-wallet';
import { cx, StatusDot } from '@/components/ui';
import type { BinaryStatusMsg } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletManagerService, type WalletMetadata } from '@/gen/walletmanager/v1/walletmanager_pb';
import { balanceNotes, type PendingWord, totalSats } from '@/lib/balance';
import { useChainBalances } from '@/lib/chain-balances';
import type { Tone } from '@/lib/l1';
import { walletPath } from '@/lib/l1';
import Link from '@/lib/link';
import { pageInMode, publicMode } from '@/lib/mode';
import { chainPages, drivechainPath, type NavPlace, type SearchEntry, type ShellPage, searchPages } from '@/lib/nav';
import { useRouter } from '@/lib/navigation';
import { pricePollMs, usePrice } from '@/lib/overview-queries';
import { usePhone } from '@/lib/phone';
import { pricePillText } from '@/lib/price';
import { type LinePoint, priceSeries, sparkPath, trendOf } from '@/lib/price-history';
import { keys, useNetwork, useSlots } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import {
  nodeStatus as chainNodeStatus,
  chainPath,
  chainTitle,
  l1Connected,
  railChains,
  railFilter,
} from '@/lib/sidechains';
import { useSolanaRow } from '@/lib/solana-queries';
import { useMoney } from '@/lib/unit';
import type { WalletBalance } from '@/lib/wallet/types';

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

/** The coin price in the top bar, such as "ECX $15.62". Nothing while no price is known. onClick opens the price page. */
export function PricePill({ onClick }: { onClick?: () => void }) {
  const { price, symbol } = usePrice();
  const text = pricePillText(symbol, price);
  if (!text) {
    return null;
  }
  return publicMode ? <PublicPricePill text={text} onClick={onClick} /> : <PricePillView text={text} points={[]} onClick={onClick} />;
}

function PublicPricePill({ text, onClick }: { text: string; onClick?: () => void }) {
  const history = usePriceHistory('1D', pricePollMs);
  const points = history.data ? (priceSeries(history.data)?.points ?? []) : [];
  return <PricePillView text={text} points={points} onClick={onClick} />;
}

const sparkWidth = 40;
const sparkHeight = 16;
const sparkStroke = 1;

/** The pill with the text and, from 2 points, a line of the points in the trend colour. */
export function PricePillView({ text, points, onClick }: { text: string; points: readonly LinePoint[]; onClick?: () => void }) {
  const className = 'flex h-11 shrink-0 items-center gap-2.5 rounded-full bg-surface px-4 text-[16px] whitespace-nowrap text-ink';
  const body = (
    <>
      {text}
      {points.length >= 2 && (
        <svg aria-hidden="true" data-testid="price-spark" width={sparkWidth} height={sparkHeight} className="shrink-0 overflow-visible">
          <path
            d={sparkPath(points, sparkWidth, sparkHeight, sparkStroke / 2)}
            fill="none"
            stroke={trendStroke[trendOf(points[points.length - 1].usd - points[0].usd)]}
            strokeWidth={sparkStroke}
            strokeLinejoin="round"
            strokeLinecap="round"
          />
        </svg>
      )}
    </>
  );
  return onClick ? (
    <button type="button" className={cx(className, 'hover:brightness-95 dark:hover:brightness-125')} onClick={onClick}>
      {body}
    </button>
  ) : (
    <span className={className}>{body}</span>
  );
}

/** A chain icon on a tile, 40 px by default, with the state dot on its corner. */
export function ChainTile({
  icon,
  framed,
  tone,
  size = 40,
}: {
  icon: ReactNode;
  framed: boolean;
  tone?: Tone | null;
  size?: number;
}) {
  return (
    <span
      style={{ width: size, height: size }}
      className={cx('relative flex shrink-0 items-center justify-center rounded-control', framed && 'border border-line bg-surface')}
    >
      {icon}
      {tone && <StatusDot tone={tone} className="absolute top-1 right-1" />}
    </span>
  );
}

function L1Tile({ framed, tone }: { framed: boolean; tone: Tone | null }) {
  const network = useNetwork();
  return <ChainTile framed={framed} tone={tone} icon={<L1Icon symbol={network.ticker.symbol} size={18} />} />;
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

function SolanaTile() {
  return <ChainTile framed={false} icon={<SunIcon size={18} className="text-tint-thunder" />} />;
}

function NavSolana({ onOpen }: { onOpen: () => void }) {
  return (
    <button type="button" className="flex h-12 items-center gap-3 rounded-control text-left text-[16px] text-ink-2 hover:text-ink" onClick={onOpen}>
      <SolanaTile />
      <span className="flex-1 truncate">Solana</span>
      <ArrowSquareOutIcon size={16} className="shrink-0" />
    </button>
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
  const solana = useSolanaRow();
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
        tile={<L1Tile framed={l1Open} tone={publicMode ? null : l1Connected(binaries) ? 'success' : 'warning'} />}
      />
      {l1Open && <div className="flex flex-col pb-2">{pages('')}</div>}
      {sidechains && (
        <>
          <NavDivider />
          <NavChain
            href={drivechainPath}
            label="Drivechain"
            selected={place.drivechain}
            tile={<ChainTile framed={place.drivechain} icon={<ArrowsLeftRightIcon size={18} />} />}
          />
          {(yours.length > 0 || solana) && <NavDivider />}
          {yours.map((b) => (
            <div key={b.name} className="flex flex-col">
              <NavChain
                href={chainPath(b.name)}
                label={chainTitle(b)}
                title={chainNodeStatus(b).label}
                selected={place.chain === b.name}
                tile={
                  <ChainTile
                    framed={place.chain === b.name}
                    tone={chainTone(b)}
                    icon={<ChainIcon name={b.name} size={18} />}
                  />
                }
              />
              {place.chain === b.name && <div className="flex flex-col pb-2">{pages(b.name)}</div>}
            </div>
          ))}
          {solana && <NavSolana onOpen={solana.open} />}
          {others.length > 0 && <NavDivider />}
          {others.map((b) => (
            <NavChain
              key={b.name}
              href={drivechainPath}
              label={chainTitle(b)}
              muted
              selected={false}
              tile={<ChainTile framed={false} icon={<ChainIcon name={b.name} size={18} className="text-ink-2" />} />}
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
  onPrice,
  onSearch,
}: {
  /** Greys the bar and turns it off. */
  locked?: boolean;
  state: NodeState;
  wallet: ReactNode;
  nodeOpen: boolean;
  onNode: () => void;
  /** Undefined shows the price with no button. */
  onPrice?: () => void;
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
        <PricePill onClick={onPrice} />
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
        <L1Tile framed tone={publicMode ? null : l1Connected(binaries) ? 'success' : 'warning'} />
      ) : (
        <ChainTile framed tone={binary ? chainTone(binary) : null} icon={<ChainIcon name={place.chain} size={18} />} />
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
      {chevron && <CaretRightIcon size={18} className="shrink-0 text-ink-2" />}
      {!chevron && !trailing && <span className="flex w-7 justify-end">{selected && <CheckIcon size={20} />}</span>}
    </>
  );
  const className = 'flex min-h-[54px] w-full shrink-0 items-center gap-3 rounded-[12px] text-left';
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

/** The balances of other wallets, by wallet id. Public mode reads only the open wallet. */
function useOtherWalletTotals(wallets: WalletMetadata[]) {
  const manager = useClient(WalletManagerService);
  return useQueries({
    queries: wallets.map((w) => ({
      queryKey: [...keys.l1, 'walletTotal', w.id],
      queryFn: async () => {
        const b = await manager.getBalance({ walletId: w.id });
        return BigInt(Math.round(b.confirmedSats + b.unconfirmedSats + b.immatureSats));
      },
      enabled: !publicMode && !w.watchOnly,
    })),
  });
}

function SelectedBadge() {
  return (
    <span className="absolute -right-0.5 -bottom-0.5 flex size-4 items-center justify-center rounded-full bg-ink text-surface ring-2 ring-surface">
      <CheckIcon size={10} />
    </span>
  );
}

function WalletLine({ name, sub }: { name: string; sub?: string }) {
  return (
    <span className="flex min-w-0 flex-1 flex-col">
      <span className="truncate text-[17px] leading-[1.25] font-semibold text-ink">{name}</span>
      {sub && <span className="truncate text-[13px] leading-[1.25] text-ink-2">{sub}</span>}
    </span>
  );
}

/** The phone chain picker: the open wallet with its chains, the other wallets, a new wallet, then the node. */
export function ChainPickerSheet({
  place,
  binaries,
  sidechains,
  wallets,
  activeWalletId,
  state,
  onSwitchWallet,
  onNewWallet,
  onClose,
}: {
  place: NavPlace;
  binaries: BinaryStatusMsg[] | null;
  sidechains: boolean;
  wallets: WalletMetadata[];
  activeWalletId: string;
  state: NodeState;
  onSwitchWallet: (wallet: WalletMetadata) => void;
  /** Null hides the New Wallet row. */
  onNewWallet: (() => void) | null;
  onClose: () => void;
}) {
  const money = useMoney();
  const network = useNetwork();
  const slots = useSlots().data;
  const [node, setNode] = useState(false);
  const active = wallets.find((w) => w.id === activeWalletId);
  const others = wallets.filter((w) => w.id !== activeWalletId);
  const totals = useOtherWalletTotals(others);
  const showSidechains = sidechains && active?.watchOnly !== true;
  const { yours, others: inactive } = railChains(binaries, place.chain, railFilter(network.id, slots));
  const balances = useChainBalances();
  const solana = useSolanaRow();
  const balanceText = (b: WalletBalance | undefined) => (b ? money.bare(totalSats(b)) : null);
  const notesText = (b: WalletBalance | undefined, pending: PendingWord) =>
    b ? balanceNotes(b, money.coin, pending).join('  ·  ') || undefined : undefined;
  const chainBalance = (name: string) => balances.sidechains.get(name);
  const all = balances.all;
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
        <div className="flex flex-col gap-2">
          <div className="flex flex-col rounded-[18px] bg-chip px-3">
            {active && (
              <>
                <div className="flex min-h-14 items-center gap-3.5">
                  <span className="relative flex shrink-0">
                    <WalletAvatar wallet={active} size={40} />
                    <SelectedBadge />
                  </span>
                  <WalletLine name={active.name || active.id} sub={all ? money.coin(totalSats(all)) : undefined} />
                </div>
                <div className="h-px shrink-0 bg-line" />
              </>
            )}
            <PickerRow
              href="/"
              leading={<L1Tile framed tone={publicMode ? null : l1Connected(binaries) ? 'success' : 'warning'} />}
              title={network.ticker.name}
              value={balanceText(balances.l1)}
              subtitle={notesText(balances.l1, 'unconfirmed')}
              selected={place.chain === '' && !place.drivechain}
              chevron={!(place.chain === '' && !place.drivechain)}
              onClick={close}
            />
            {showSidechains &&
              yours.map((b) => (
                <PickerRow
                  key={b.name}
                  href={chainPath(b.name)}
                  leading={<ChainTile framed tone={chainTone(b)} icon={<ChainIcon name={b.name} size={18} />} />}
                  title={chainTitle(b)}
                  value={balanceText(chainBalance(b.name))}
                  subtitle={notesText(chainBalance(b.name), 'pending')}
                  selected={b.name === place.chain}
                  chevron={b.name !== place.chain}
                  onClick={close}
                />
              ))}
            {showSidechains && solana && (
              <PickerRow
                leading={<ChainTile framed icon={<SunIcon size={18} className="text-tint-thunder" />} />}
                title="Solana"
                value={solana.balanceSats === undefined ? null : money.bare(solana.balanceSats)}
                trailing={<ArrowSquareOutIcon size={18} className="shrink-0 text-ink-2" />}
                onClick={() => {
                  solana.open();
                  close();
                }}
              />
            )}
            {showSidechains &&
              inactive.map((b) => (
                <PickerRow
                  key={b.name}
                  href={chainPath(b.name)}
                  leading={<ChainTile framed icon={<ChainIcon name={b.name} size={18} className="text-ink-2" />} />}
                  title={chainTitle(b)}
                  muted
                  chevron
                  onClick={close}
                />
              ))}
          </div>
          {others.map((w, i) => {
            const total = totals[i]?.data;
            return (
              <button
                key={w.id}
                type="button"
                className="flex min-h-14 items-center gap-3.5 px-3 text-left"
                onClick={() => {
                  close();
                  onSwitchWallet(w);
                }}
              >
                <WalletAvatar wallet={w} size={40} />
                <WalletLine
                  name={w.name || w.id}
                  sub={w.watchOnly ? 'Watch-only' : total === undefined ? undefined : money.coin(total)}
                />
                <CaretRightIcon size={18} className="shrink-0 text-ink-2" />
              </button>
            );
          })}
          <div className="h-px shrink-0 bg-line" />
          {onNewWallet && (
            <button
              type="button"
              className="flex min-h-14 items-center gap-3.5 px-3 text-left"
              onClick={() => {
                close();
                onNewWallet();
              }}
            >
              <span aria-hidden="true" className="flex size-10 shrink-0 items-center justify-center rounded-full bg-chip text-[22px] text-ink-2">+</span>
              <span className="truncate text-[17px] leading-[1.25] text-ink">New Wallet</span>
            </button>
          )}
          <div className="px-3">
            <PickerRow
              leading={<StatusDot tone={state.tone} />}
              title="Node"
              subtitle={state.text}
              chevron
              onClick={() => setNode(true)}
            />
          </div>
        </div>
      )}
    </BottomSheet>
  );
}
