'use client';

import { type CSSProperties, type ReactNode, type PointerEvent as ReactPointerEvent, useEffect, useRef, useState, useSyncExternalStore } from 'react';
import { BlockExplorer } from '@/components/block-explorer';
import { CoinNewsCard } from '@/components/coin-news';
import { DeniabilityPage } from '@/components/deniability';
import { Dialog } from '@/components/dialog';
import { GraffitiExplorer } from '@/components/graffiti';
import { CheckIcon, MinusIcon, PlusIcon } from '@/components/icons';
import { LatestBlocksCard, LatestTransactionsCard } from '@/components/latest-chain';
import { MempoolCard } from '@/components/mempool-card';
import { NetworkStatsCard, NetworkTrafficCard, PeersCard } from '@/components/network';
import {
  ChainActivityCard,
  DrivechainActivityCard,
  DrivechainEventPanel,
  FireplaceStrip,
  QuoteBar,
  SoftForksCard,
} from '@/components/overview';
import { SmallButton } from '@/components/settings-ui';
import { SidechainsCompact } from '@/components/sidechains';
import { Button, cx, InlineError } from '@/components/ui';
import type { DrivechainEvent } from '@/gen/drivechain/v1/drivechain_pb';
import {
  addWidget,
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
import { drivechainEventId } from '@/lib/overview';
import { useDrivechainActivity } from '@/lib/overview-queries';
import { usePhone } from '@/lib/phone';

type Drivechain = { selected: string | null; onSelect: (event: DrivechainEvent) => void };

const tableHeight = 'max-h-[440px] md:h-[440px]';
const longPressMs = 300;
const pressSlop = 8;

function HomepageWidget({ id, drivechain }: { id: string; drivechain: Drivechain }) {
  switch (id) {
    case 'quote_bar':
      return <QuoteBar />;
    case 'fireplace_stats':
      return <FireplaceStrip />;
    case 'coin_news':
      return <CoinNewsCard className={tableHeight} />;
    case 'drivechain_activity':
      return <DrivechainActivityCard className={tableHeight} selected={drivechain.selected} onSelect={drivechain.onSelect} />;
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
      return <DeniabilityPage className="h-[300px] flex-none" />;
    case 'sidechains_compact':
      return <SidechainsCompact />;
    case 'network_traffic':
      return <NetworkTrafficCard />;
    case 'network_stats':
      return <NetworkStatsCard />;
    case 'peers_table':
      return <PeersCard />;
    case 'block_explorer':
      return <BlockExplorer embedded className="h-[500px] shrink-0" />;
    case 'graffiti_explorer':
      return <GraffitiExplorer className="h-[500px] shrink-0" />;
    default:
      return null;
  }
}

function Preview({ id }: { id: string }) {
  return (
    <div inert className="pointer-events-none grid min-w-0">
      <HomepageWidget id={id} drivechain={{ selected: null, onSelect: () => {} }} />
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
    <div style={style} className="grid shrink-0 grid-cols-1 gap-3 xl:grid-cols-(--homepage-cols)">
      {entries.map((e) => render(e, true))}
    </div>
  );
}

/** The saved homepage widgets. */
export function useHomepage(): WidgetConfig[] {
  return useSyncExternalStore(subscribeHomepage, readHomepage, () => defaultHomepage);
}

/** The homepage widgets. In edit mode the user drags, removes and adds widgets. */
export function HomepageView({ drivechain }: { drivechain: Drivechain }) {
  const phone = usePhone();
  const saved = useHomepage();
  const [draft, setDraft] = useState<WidgetConfig[] | null>(null);
  const [library, setLibrary] = useState(false);
  const [saveError, setSaveError] = useState<string | null>(null);
  const [dragged, setDragged] = useState<string | null>(null);
  const feedback = useRef<HTMLDivElement>(null);
  const grab = useRef({ x: 0, y: 0, width: 0 });
  const widgets = draft ?? saved;
  const rows = homepageRows(widgets, phone);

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
      if (id && id !== dragged) {
        setDraft((d) => (d ? moveWidget(d, dragged, id) : d));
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
  }, [dragged]);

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
    setDraft(null);
  };

  const render = (entry: WidgetEntry, paired: boolean) => {
    const id = entry.info.id;
    if (!draft) {
      return <HomepageWidget key={id} id={id} drivechain={drivechain} />;
    }
    return (
      <EditableCell
        key={id}
        info={entry.info}
        dragging={dragged === id}
        paired={paired}
        onBegin={begin}
        onRemove={() => setDraft((d) => (d ? removeWidget(d, id) : d))}
      >
        <HomepageWidget id={id} drivechain={drivechain} />
      </EditableCell>
    );
  };

  return (
    <>
      {rows.map((entries) => (
        <Row key={entries.map((e) => e.info.id).join('+')} entries={entries} render={render} />
      ))}
      {!draft && (
        <div className="flex shrink-0 justify-center">
          <SmallButton variant="secondary" onClick={() => setDraft([...saved])}>
            Edit homepage
          </SmallButton>
        </div>
      )}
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
      {dragged && (
        <div
          ref={feedback}
          inert
          className="pointer-events-none fixed top-0 left-0 z-50 grid origin-top-left rounded-card shadow-[0_8px_24px_rgba(0,0,0,0.35)]"
        >
          <HomepageWidget id={dragged} drivechain={{ selected: null, onSelect: () => {} }} />
        </div>
      )}
      {library && draft && (
        <WidgetLibrary
          widgets={draft}
          phone={phone}
          onAdd={(id, size) => {
            setDraft((d) => (d ? addWidget(d, id, size) : d));
            setLibrary(false);
          }}
          onClose={() => setLibrary(false)}
        />
      )}
    </>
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
          <Preview id={info.id} />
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
        <Preview id={info.id} />
      </div>
      <Button type="submit">{current === null ? 'Add' : 'Save'}</Button>
    </Dialog>
  );
}

/** The Overview page: the homepage widgets, and the panel of the selected drivechain event. */
export function Overview() {
  const phone = usePhone();
  const { events } = useDrivechainActivity();
  const [selected, setSelected] = useState<string | null>(null);
  const event = events.find((e) => drivechainEventId(e) === selected) ?? null;
  return (
    <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
      <div className={cx('flex min-w-0 flex-1 flex-col gap-3', phone && event && 'hidden')}>
        <HomepageView drivechain={{ selected, onSelect: (e) => setSelected(drivechainEventId(e)) }} />
      </div>
      {event && <DrivechainEventPanel key={selected} event={event} onClose={() => setSelected(null)} />}
    </div>
  );
}
