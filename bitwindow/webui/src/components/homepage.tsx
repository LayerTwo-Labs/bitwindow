'use client';

import { useRouter } from 'next/navigation';
import { type CSSProperties, type ReactNode, type PointerEvent as ReactPointerEvent, useEffect, useRef, useState, useSyncExternalStore } from 'react';
import { ActivityCard, useL1Activity } from '@/components/activity-card';
import { BlockExplorer } from '@/components/block-explorer';
import { CoinNewsSection } from '@/components/coin-news';
import { DeniabilityCard } from '@/components/deniability';
import { Dialog } from '@/components/dialog';
import { DrivechainActivitySection, DrivechainEventReceipt } from '@/components/drivechain-events';
import { useGetCoins } from '@/components/faucet';
import { GraffitiCard } from '@/components/graffiti';
import { HomePanelsProvider, topicsPanel, useHomePanelState, useHomePanels } from '@/components/home-panels';
import { HomeStatCards, LatestBlocksPanel, MempoolPanel } from '@/components/home-stats';
import { CheckIcon, MinusIcon, PlusIcon } from '@/components/icons';
import { LatestBlocksCard, LatestTransactionsCard } from '@/components/latest-chain';
import { MempoolCard } from '@/components/mempool-card';
import { useMiningStore } from '@/components/mining-store';
import { Hero } from '@/components/modern/hero';
import { Icon } from '@/components/modern/icon';
import { Columns } from '@/components/modern/page';
import { Action, ActionRow, Card, Row as ModernRow } from '@/components/modern/parts';
import { NetworkStatsCard, NetworkTrafficCard, PeersCard } from '@/components/network';
import { useMoney } from '@/components/news-parts';
import { ChainActivityCard, FireplaceStrip, QuoteBar, SoftForksCard } from '@/components/overview';
import { useActivity } from '@/components/sidechain-activity';
import { MovePanel } from '@/components/sidechain-move';
import { SidechainsCompact } from '@/components/sidechains';
import { Button, cx, InlineError } from '@/components/ui';
import { useWalletPanels } from '@/components/wallet-receipt';
import {
  addWidget,
  coverIds,
  currentSize,
  defaultHomepage,
  homepageRows,
  moveWidget,
  readHomepage,
  removeWidget,
  sizeLabel,
  storeHomepage,
  subscribeHomepage,
  type WidgetConfig,
  type WidgetEntry,
  type WidgetInfo,
  type WidgetSize,
  widgetGroups,
} from '@/lib/homepage';
import { walletPath } from '@/lib/l1';
import { drivechainPath } from '@/lib/nav';
import { usePrice } from '@/lib/overview-queries';
import { usePhone } from '@/lib/phone';
import { formatUsd } from '@/lib/price';
import { useNetwork, useWallets } from '@/lib/queries';
import quotes from '@/lib/quotes.json';
import { sidechainsOnNetwork } from '@/lib/sidechains';
import { timestampFilePath } from '@/lib/timestamps';
import { withdrawalsOnTheWayIn } from '@/lib/wallet-activity';
import { useWalletBalance } from '@/lib/wallet-hooks';

const tableHeight = 'max-h-[440px] md:h-[440px]';
const longPressMs = 300;
const pressSlop = 8;
const quoteId = 'quote_bar';

/** The stories, the drivechain events and the state of the chain: the full Coin News widget of Home. */
function HomeOverview() {
  const router = useRouter();
  const panels = useHomePanels();
  const network = useNetwork();
  const { ticker } = useMoney();
  return (
    <div className="flex flex-col pt-2">
      <CoinNewsSection onSeeAll={() => router.push('/?view=news')} />
      <div className="h-6" />
      <DrivechainActivitySection
        slot={null}
        ticker={ticker}
        onOpen={(event) => panels.show((close) => <DrivechainEventReceipt event={event} ticker={ticker} onClose={close} />)}
        onSeeAll={sidechainsOnNetwork(network.id) ? () => router.push(drivechainPath) : null}
      />
      <div className="h-4" />
      <HomeStatCards
        onBlocks={() => panels.show((close) => <LatestBlocksPanel onClose={close} />)}
        onMempool={() => panels.show((close) => <MempoolPanel onClose={close} />)}
      />
    </div>
  );
}

function HomepageWidget({ id, size }: { id: string; size: WidgetSize }) {
  switch (id) {
    case 'quote_bar':
      return <QuoteBar />;
    case 'fireplace_stats':
      return <FireplaceStrip />;
    case 'coin_news':
      return size === 'full' ? <HomeOverview /> : <CoinNewsSection onSeeAll={() => window.location.assign('/?view=news')} />;
    case 'drivechain_activity':
      return <DrivechainWidget />;
    case 'chain_activity':
      return <ChainActivityCard className={tableHeight} />;
    case 'soft_forks':
      return <SoftForksCard className="self-start" />;
    case 'latest_transactions':
      return <LatestTransactionsCard />;
    case 'latest_blocks':
      return <LatestBlocksCard />;
    case 'mempool':
      return <MempoolCard />;
    case 'deniability':
      return <DeniabilityCard className="flex-none" />;
    case 'sidechains_compact':
      return <SidechainsCompact />;
    case 'network_traffic':
      return <NetworkTrafficCard />;
    case 'network_stats':
      return <NetworkStatsCard />;
    case 'peers_table':
      return <PeersCard />;
    case 'block_explorer':
      return <BlockExplorer embedded />;
    case 'graffiti_explorer':
      return <GraffitiCard />;
    default:
      return null;
  }
}

function DrivechainWidget() {
  const panels = useHomePanels();
  const { ticker } = useMoney();
  return (
    <DrivechainActivitySection
      slot={null}
      ticker={ticker}
      onOpen={(event) => panels.show((close) => <DrivechainEventReceipt event={event} ticker={ticker} onClose={close} />)}
      onSeeAll={null}
    />
  );
}

function Preview({ id, size }: { id: string; size: WidgetSize }) {
  return (
    <div inert className="pointer-events-none grid min-w-0">
      <HomepageWidget id={id} size={size} />
    </div>
  );
}

function RoundBadge({ icon, light, label, onClick }: { icon: ReactNode; light?: boolean; label?: string; onClick?: () => void }) {
  const look = cx('flex size-6 items-center justify-center rounded-full', light ? 'bg-sunken text-ink' : 'bg-ink text-surface');
  if (!onClick) {
    return <span className={cx('absolute -top-2 -left-2', look)}>{icon}</span>;
  }
  return (
    <button
      type="button"
      aria-label={label}
      data-no-drag
      onClick={onClick}
      className={cx('absolute -top-2 -left-2 z-10 before:absolute before:-inset-2.5 before:content-[""]', look)}
    >
      {icon}
    </button>
  );
}

function Row({ entries, render }: { entries: WidgetEntry[]; render: (entry: WidgetEntry, paired: boolean) => ReactNode }) {
  if (entries.length === 1) {
    return render(entries[0], false);
  }
  const style = { '--homepage-cols': entries.map((e) => `minmax(0,${e.info.weight}fr)`).join(' ') } as CSSProperties;
  return (
    <div style={style} className="grid shrink-0 grid-cols-1 gap-4 xl:grid-cols-(--homepage-cols)">
      {entries.map((e) => render(e, true))}
    </div>
  );
}

/** The saved homepage widgets. */
export function useHomepage(): WidgetConfig[] {
  return useSyncExternalStore(subscribeHomepage, readHomepage, () => defaultHomepage);
}

/** The homepage widgets. draft non-null is the edit mode: the user drags, removes and adds widgets. */
export function HomepageView({
  draft,
  onDraft,
  header,
  footer,
}: {
  draft: WidgetConfig[] | null;
  onDraft: (draft: WidgetConfig[] | null) => void;
  header?: ReactNode;
  footer?: ReactNode;
}) {
  const phone = usePhone();
  const saved = useHomepage();
  const [library, setLibrary] = useState(false);
  const [saveError, setSaveError] = useState<string | null>(null);
  const [dragged, setDragged] = useState<string | null>(null);
  const feedback = useRef<HTMLDivElement>(null);
  const grab = useRef({ x: 0, y: 0, width: 0 });
  const draftRef = useRef(draft);
  draftRef.current = draft;
  const widgets = draft ?? saved;
  const hidden = new Set([...coverIds(widgets), ...(draft ? [] : [quoteId])]);
  const rows = homepageRows(
    widgets.filter((w) => !hidden.has(w.widgetId)),
    phone,
  );

  useEffect(() => {
    if (!dragged) {
      return;
    }
    const place = (x: number, y: number) => {
      const el = feedback.current;
      if (el) {
        el.style.transform = `translate(${x - grab.current.x}px, ${y - grab.current.y}px) scale(1.04)`;
      }
    };
    const move = (e: PointerEvent) => {
      place(e.clientX, e.clientY);
      const target = document.elementFromPoint(e.clientX, e.clientY)?.closest<HTMLElement>('[data-widget-id]');
      const id = target?.dataset.widgetId;
      const current = draftRef.current;
      if (id && id !== dragged && current) {
        onDraft(moveWidget(current, dragged, id));
      }
    };
    const end = () => setDragged(null);
    const noScroll = (e: TouchEvent) => e.preventDefault();
    window.addEventListener('pointermove', move);
    window.addEventListener('pointerup', end);
    window.addEventListener('pointercancel', end);
    window.addEventListener('touchmove', noScroll, { passive: false });
    return () => {
      window.removeEventListener('pointermove', move);
      window.removeEventListener('pointerup', end);
      window.removeEventListener('pointercancel', end);
      window.removeEventListener('touchmove', noScroll);
    };
  }, [dragged, onDraft]);

  const begin = (id: string, cell: HTMLElement, x: number, y: number) => {
    const box = cell.getBoundingClientRect();
    grab.current = { x: x - box.left, y: y - box.top, width: box.width };
    setDragged(id);
    requestAnimationFrame(() => {
      const el = feedback.current;
      if (el) {
        el.style.width = `${box.width}px`;
        el.style.transform = `translate(${box.left}px, ${box.top}px) scale(1.04)`;
      }
    });
  };

  const done = () => {
    if (!draft) {
      return;
    }
    try {
      storeHomepage(draft);
    } catch (e) {
      setSaveError(`Could not save the homepage: ${e instanceof Error ? e.message : String(e)}`);
      return;
    }
    setSaveError(null);
    onDraft(null);
  };

  const render = (entry: WidgetEntry, paired: boolean) => {
    const id = entry.info.id;
    if (!draft) {
      return <HomepageWidget key={id} id={id} size={entry.size} />;
    }
    return (
      <EditableCell
        key={id}
        info={entry.info}
        dragging={dragged === id}
        paired={paired}
        onBegin={begin}
        onRemove={() => onDraft(removeWidget(draft, id))}
      >
        <HomepageWidget id={id} size={entry.size} />
      </EditableCell>
    );
  };
  const draggedEntry = dragged ? rows.flat().find((e) => e.info.id === dragged) : undefined;

  return (
    <div className="flex flex-col gap-4">
      {!draft && header}
      {rows.map((entries) => (
        <Row key={entries.map((e) => e.info.id).join('+')} entries={entries} render={render} />
      ))}
      {!draft && footer}
      {draft && (
        <div className="sticky -bottom-3 z-20 -mx-3 -mb-3 flex shrink-0 flex-col gap-2 border-t border-line bg-canvas px-3 py-2.5">
          {saveError && <InlineError>{saveError}</InlineError>}
          <div className="flex justify-end gap-2">
            <Button variant="secondary" onClick={() => setLibrary(true)}>
              Add Widget
            </Button>
            <Button onClick={done}>Done</Button>
          </div>
        </div>
      )}
      {draggedEntry && (
        <div
          ref={feedback}
          inert
          className="pointer-events-none fixed top-0 left-0 z-50 grid origin-top-left rounded-card shadow-[0_8px_24px_rgba(0,0,0,0.35)]"
        >
          <HomepageWidget id={draggedEntry.info.id} size={draggedEntry.size} />
        </div>
      )}
      {library && draft && (
        <WidgetLibrary
          widgets={draft}
          phone={phone}
          onAdd={(id, size) => {
            onDraft(addWidget(draft, id, size));
            setLibrary(false);
          }}
          onClose={() => setLibrary(false)}
        />
      )}
    </div>
  );
}

function EditableCell({
  info,
  dragging,
  paired,
  onBegin,
  onRemove,
  children,
}: {
  info: WidgetInfo;
  dragging: boolean;
  paired: boolean;
  onBegin: (id: string, cell: HTMLElement, x: number, y: number) => void;
  onRemove: () => void;
  children: ReactNode;
}) {
  const press = useRef<{ timer: number; x: number; y: number } | null>(null);
  const cancel = () => {
    if (press.current) {
      window.clearTimeout(press.current.timer);
      press.current = null;
    }
  };
  useEffect(
    () => () => {
      if (press.current) {
        window.clearTimeout(press.current.timer);
      }
    },
    [],
  );

  const down = (e: ReactPointerEvent<HTMLDivElement>) => {
    if ((e.target as HTMLElement).closest('[data-no-drag]') || e.button !== 0) {
      return;
    }
    const cell = e.currentTarget;
    const { clientX: x, clientY: y } = e;
    if (e.pointerType === 'mouse') {
      e.preventDefault();
      onBegin(info.id, cell, x, y);
      return;
    }
    cancel();
    press.current = {
      x,
      y,
      timer: window.setTimeout(() => {
        press.current = null;
        onBegin(info.id, cell, x, y);
      }, longPressMs),
    };
  };
  const move = (e: ReactPointerEvent) => {
    if (press.current && Math.hypot(e.clientX - press.current.x, e.clientY - press.current.y) > pressSlop) {
      cancel();
    }
  };

  return (
    <div
      data-widget-id={info.id}
      role="group"
      aria-label={info.name}
      onPointerDown={down}
      onPointerMove={move}
      onPointerUp={cancel}
      onPointerCancel={cancel}
      onContextMenu={(e) => e.preventDefault()}
      className={cx('relative flex min-w-0 shrink-0 cursor-grab flex-col select-none [-webkit-touch-callout:none]', paired && 'xl:self-start')}
    >
      <div inert className={cx('pointer-events-none grid min-w-0', dragging && 'opacity-0')}>
        {children}
      </div>
      {dragging ? (
        <div className="absolute inset-0 rounded-card bg-sunken" />
      ) : (
        <>
          <div className="pointer-events-none absolute inset-0 rounded-card border border-dashed border-ink-2" />
          <RoundBadge icon={<MinusIcon size={14} />} label={`Remove ${info.name}`} onClick={onRemove} />
        </>
      )}
    </div>
  );
}

/** Lists every widget of the catalog. A pick opens the size dialog. */
function WidgetLibrary({
  widgets,
  phone,
  onAdd,
  onClose,
}: {
  widgets: WidgetConfig[];
  phone: boolean;
  onAdd: (id: string, size: WidgetSize) => void;
  onClose: () => void;
}) {
  const [picked, setPicked] = useState<WidgetInfo | null>(null);
  const canPick = (info: WidgetInfo) => currentSize(widgets, info) === null || info.sizes.length > 1;

  const cell = (info: WidgetInfo) => {
    const onHomepage = currentSize(widgets, info) !== null;
    return (
      <button
        key={info.id}
        type="button"
        aria-label={info.name}
        disabled={!canPick(info)}
        onClick={() => setPicked(info)}
        className="relative block min-w-0 text-left enabled:cursor-pointer"
      >
        <div className={cx(onHomepage && 'opacity-45')}>
          <Preview id={info.id} size={info.sizes[info.sizes.length - 1]} />
        </div>
        <RoundBadge icon={onHomepage ? <CheckIcon size={14} /> : <PlusIcon size={14} />} light={onHomepage} />
      </button>
    );
  };

  const phoneRow = (info: WidgetInfo) => {
    const onHomepage = currentSize(widgets, info) !== null;
    return (
      <button
        key={info.id}
        type="button"
        disabled={!canPick(info)}
        onClick={() => setPicked(info)}
        className="flex min-h-11 items-center gap-3 border-b border-sunken py-3 text-left last:border-b-0"
      >
        <span className="flex min-w-0 flex-1 flex-col gap-0.5">
          <span className="text-[13px] font-semibold">{info.name}</span>
          {info.subtitle && <span className="text-[12px] text-ink-2">{info.subtitle}</span>}
        </span>
        {onHomepage ? <CheckIcon size={14} className="text-ink-2" /> : <PlusIcon size={14} className="text-ink-2" />}
      </button>
    );
  };

  const desktopRows = (infos: WidgetInfo[]) => {
    const rows: ReactNode[] = [];
    let waiting: WidgetInfo | null = null;
    const flush = (second: WidgetInfo | null) => {
      if (!waiting) {
        return;
      }
      rows.push(
        <div key={waiting.id} className="grid grid-cols-2 items-start gap-4">
          {cell(waiting)}
          {second ? cell(second) : <span />}
        </div>,
      );
      waiting = null;
    };
    for (const info of infos) {
      if (info.sizes[0] !== 'half') {
        flush(null);
        rows.push(cell(info));
      } else if (!waiting) {
        waiting = info;
      } else {
        flush(info);
      }
    }
    flush(null);
    return rows;
  };

  return (
    <>
      <Dialog title="Add Widget" className="w-[1000px]" onClose={onClose} onSubmit={() => {}}>
        <div className={cx('flex flex-col', phone ? 'gap-2' : 'gap-4 p-2')}>
          {widgetGroups().map(({ group, widgets: infos }) =>
            phone ? (
              <div key={group} className="flex flex-col">
                <h3 className="text-[16px] font-semibold">{group}</h3>
                {infos.map(phoneRow)}
              </div>
            ) : (
              <div key={group} className="flex flex-col gap-4">
                <h3 className="text-[15px] font-semibold">{group}</h3>
                {desktopRows(infos)}
              </div>
            ),
          )}
        </div>
      </Dialog>
      {picked && (
        <WidgetSizeDialog
          info={picked}
          current={currentSize(widgets, picked)}
          onPick={(size) => onAdd(picked.id, size)}
          onClose={() => setPicked(null)}
        />
      )}
    </>
  );
}

/** Shows a widget in each size it has, and adds it in the size the user picks. */
function WidgetSizeDialog({
  info,
  current,
  onPick,
  onClose,
}: {
  info: WidgetInfo;
  current: WidgetSize | null;
  onPick: (size: WidgetSize) => void;
  onClose: () => void;
}) {
  const [size, setSize] = useState<WidgetSize>(current ?? info.sizes[0]);
  return (
    <Dialog title={info.name} className="w-[1000px]" onClose={onClose} onSubmit={() => onPick(size)}>
      {info.sizes.length > 1 && (
        <div role="tablist" className="flex self-start rounded-card bg-sunken p-[3px]">
          {info.sizes.map((s) => (
            <button
              key={s}
              type="button"
              role="tab"
              aria-selected={s === size}
              onClick={() => setSize(s)}
              className={cx(
                'flex h-[27px] items-center rounded-control px-3 text-[14px] whitespace-nowrap',
                s === size ? 'bg-surface font-semibold text-ink' : 'text-ink-2 hover:text-ink',
              )}
            >
              {sizeLabel[s]}
            </button>
          ))}
        </div>
      )}
      <div className={cx(size === 'half' && 'sm:w-[calc(50%-8px)]')}>
        <Preview id={info.id} size={size} />
      </div>
      <Button type="submit">{current === null ? 'Add' : 'Save'}</Button>
    </Dialog>
  );
}

/** The total of the wallet on L1 and Thunder. A tap opens Drivechain. */
function AllChainsCard() {
  const router = useRouter();
  const { coin } = useMoney();
  const l1 = useWalletBalance('l1');
  const thunder = useWalletBalance('thunder');
  const total = l1.data && (thunder.data || thunder.error) ? l1.data.confirmedSats + (thunder.data?.confirmedSats ?? 0n) : null;
  return (
    <button
      type="button"
      onClick={() => router.push(drivechainPath)}
      className="flex w-full items-center gap-3 rounded-[20px] bg-surface p-5 text-left hover:brightness-[0.98]"
    >
      <Icon name="layers" size={20} />
      <span className="min-w-0 flex-1 truncate text-[16px]">All Chains</span>
      <span className="shrink-0 text-[16px]">{total === null ? '-' : coin(total)}</span>
      <Icon name="chevronRight" size={14} className="shrink-0 text-ink-2" />
    </button>
  );
}

/** The top of Home: the balance, the round actions and the total of every chain. */
function HomeHero() {
  const router = useRouter();
  const panels = useHomePanels();
  const network = useNetwork();
  const { coin, subunits, ticker } = useMoney();
  const balance = useWalletBalance('l1');
  const wallets = useWallets();
  const price = usePrice();
  const moves = useActivity();
  const coins = useGetCoins();
  const miner = useMiningStore();
  const sidechains = sidechainsOnNetwork(network.id);
  const noWallet = wallets.data !== undefined && wallets.data.wallets.length === 0;
  const error = balance.error ? balance.error.message : null;
  const b = !noWallet && !error ? balance.data : undefined;
  const arriving = withdrawalsOnTheWayIn(moves.items).reduce((sum, m) => sum + m.amountSats, 0n);
  const usd = price.price && price.price.usd > 0 ? `${ticker.symbol} ${formatUsd(price.price.usd)}` : null;
  return (
    <Hero
      balance={b ? coin(b.confirmedSats) : null}
      placeholder={noWallet ? 'No wallet' : '-'}
      loading={!noWallet && !error && !balance.data}
      error={error}
      other={b ? subunits(b.confirmedSats) : undefined}
      price={usd}
      notes={[
        ...(b && b.pendingSats > 0n ? [`${coin(b.pendingSats)} unconfirmed`] : []),
        ...(b && arriving > 0n ? [`${coin(arriving)} on the way in`] : []),
      ]}
      actions={
        <ActionRow>
          <Action icon="arrowUp" label="Send" onClick={() => router.push('/send')} />
          <Action icon="arrowDown" label="Receive" onClick={() => router.push('/receive')} />
          {sidechains && <Action
              icon="arrowRightLeft"
              label="Move"
              onClick={() => panels.show((close) => <MovePanel slot={null} withdraw={false} onClose={close} />)}
            />}
          {coins.shown && (
            <div title={coins.error ?? undefined}>
              <Action
                icon="coins"
                label={coins.error ? 'Failed' : 'Get Coins'}
                loading={coins.claiming}
                onClick={() => void coins.claim()}
              />
            </div>
          )}
          {miner.regtest && (
            <div
              title={miner.state.error ?? (miner.ready ? 'Mine one block to your wallet' : 'Waiting for the enforcer')}
            >
              <Action
                icon="pickaxe"
                label={miner.state.error ? 'Failed' : 'New Block'}
                loading={miner.state.mining}
                onClick={miner.ready && !miner.state.mining ? miner.requestBlock : null}
              />
            </div>
          )}
        </ActionRow>
      }
      footer={sidechains && !noWallet ? <AllChainsCard /> : undefined}
    />
  );
}

const quoteInterval = 5 * 60_000;

/** A quote under the last card. It goes to the next quote every 5 minutes. */
function HomeQuote() {
  const [index, setIndex] = useState(0);
  useEffect(() => {
    const timer = setTimeout(() => setIndex((index + 1) % quotes.length), quoteInterval);
    return () => clearTimeout(timer);
  }, [index]);
  const quote = quotes[index];
  return (
    <figure className="flex flex-col items-center gap-1 py-5 text-center text-[14px] leading-[1.25] text-ink-2">
      <blockquote className="line-clamp-3">{`“${quote.quote}”`}</blockquote>
      <figcaption>{quote.author}</figcaption>
    </figure>
  );
}

/** The last card of Home, and the quote under it. */
function HomeFooter({ quote, onEdit }: { quote: boolean; onEdit: () => void }) {
  const router = useRouter();
  return (
    <div className="flex flex-col">
      <Card title="Other Actions">
        <ModernRow icon="iconPen" title="Edit Home Page" subtitle="Choose cards and order" chevron onClick={onEdit} />
        <ModernRow icon="clipboardPaste" title="Write a Check" chevron onClick={() => router.push('/checks')} />
        <ModernRow icon="clock" title="Timestamp File(s)" chevron onClick={() => router.push(timestampFilePath)} />
      </Card>
      {quote && <HomeQuote />}
    </div>
  );
}

/** The Home page of L1: the balance, the widgets of the user, and the last activity beside them. panel shows in the right column. */
export function Home({ panel }: { panel?: ReactNode }) {
  const router = useRouter();
  const state = useHomePanelState();
  const saved = useHomepage();
  const wallets = useWallets();
  const activity = useL1Activity();
  const receipts = useWalletPanels(activity.entries, activity.walletId);
  const [draft, setDraft] = useState<WidgetConfig[] | null>(null);
  const noWallet = wallets.data !== undefined && wallets.data.wallets.length === 0;
  const widgets = draft ?? saved;
  const open = (render: Parameters<typeof state.panels.show>[0]) => {
    receipts.close();
    state.panels.show(render);
  };
  return (
    <HomePanelsProvider value={{ show: open, manageTopics: () => open(topicsPanel) }}>
      <Columns
        side={
          draft || noWallet ? undefined : (
            <ActivityCard
              onOpen={(entry) => {
                state.close();
                receipts.open(entry);
              }}
              onSeeAll={() => router.push(walletPath)}
            />
          )
        }
        panel={panel ?? receipts.panel ?? state.panel}
      >
        <HomepageView
          draft={draft}
          onDraft={setDraft}
          header={<HomeHero />}
          footer={<HomeFooter quote={widgets.some((w) => w.widgetId === quoteId)} onEdit={() => setDraft([...saved])} />}
        />
      </Columns>
      {receipts.dialog}
    </HomePanelsProvider>
  );
}
