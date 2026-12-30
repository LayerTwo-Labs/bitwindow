'use client';

import { createContext, isValidElement, type ReactNode, type Ref, useContext, useEffect, useMemo, useRef, useState } from 'react';
import { Field } from '@/components/modern/field';
import {
  Button,
  CardError,
  CardHead,
  Empty,
  FilterPill,
  FormError,
  type Lines,
  PageHead,
  RoundButton,
  SkeletonRows,
} from '@/components/modern/parts';
import { useSheetMotion } from '@/components/sheet-motion';
import { cx, Menu } from '@/components/ui';
import { useAppRouter } from '@/lib/app-router';
import { historyDepth } from '@/lib/history-depth';
import { backPath } from '@/lib/nav';
import { usePhone } from '@/lib/phone';

/** One item of a filter or "…" menu. */
export type MenuItem = { label: string; onSelect: () => void; checked?: boolean; icon?: ReactNode };

/** The search of a page: the text that the page filters by, and the hint of its field. */
export type Search = { query: string; onQuery: (query: string) => void; placeholder: string; onSubmit?: () => void };

/** An active filter, which a tap clears. */
export type Pill = { label: string; onClear: () => void };

/** The way back of a page that is not a tab: the page before it, or its tab page. */
export function useBack(): () => void {
  const router = useAppRouter();
  return () => {
    if (historyDepth() > 0) {
      router.back();
    } else {
      router.push(backPath(window.location.pathname));
    }
  };
}

/** A round button that opens a menu. */
export function MenuButton({
  icon = 'ellipsis',
  label,
  items,
  onCard = false,
}: {
  icon?: 'ellipsis' | 'menu';
  label: string;
  items: MenuItem[];
  onCard?: boolean;
}) {
  return (
    <Menu items={items} trigger={(toggle) => <RoundButton icon={icon} label={label} onClick={toggle} onCard={onCard} />} />
  );
}

/** Where a phone shows a Panel: in the page, in a sheet at the bottom, or over the whole screen. */
type PanelPlace = 'inline' | 'sheet' | 'page';

const PlaceOfPanel = createContext<PanelPlace>('inline');

interface SheetControl {
  /** The close of the Panel in the sheet, or null while it cannot close. */
  setCloser: (closer: (() => void) | null) => void;
  close: () => void;
  reopen: () => void;
}

const SheetContext = createContext<SheetControl | null>(null);

/** The dim and blur under a phone sheet. A wider window shows its panels with no dim. */
export function Scrim({ className, ref, onTap }: { className?: string; ref?: Ref<HTMLDivElement>; onTap?: () => void }) {
  return <div ref={ref} aria-hidden="true" onMouseDown={onTap} className={cx('fixed inset-0 z-40 bg-black/55 backdrop-blur-[6px] sm:hidden', className)} />;
}

/**
 * The aside of a Panel. A phone shows it as a bottom sheet over a scrim, which a drag down closes, or with page over
 * the whole screen.
 */
export function PanelAside({ page = false, className, children }: { page?: boolean; className: string; children: ReactNode }) {
  const phone = usePhone();
  const closer = useRef<(() => void) | null>(null);
  const motion = useSheetMotion<HTMLElement>({
    enabled: phone && !page,
    onClose: () => closer.current?.(),
    canClose: () => closer.current !== null,
  });
  const { close, reopen } = motion;
  const control = useMemo<SheetControl>(
    () => ({
      setCloser: (next) => {
        closer.current = next;
      },
      close,
      reopen,
    }),
    [close, reopen],
  );
  return (
    <>
      {!page && <Scrim ref={motion.scrim} onTap={phone ? close : undefined} />}
      <aside ref={motion.sheet} aria-label="Panel" className={className} {...motion.pointer}>
        <SheetContext value={page ? null : control}>
          <PlaceOfPanel value={page ? 'page' : 'sheet'}>{children}</PlaceOfPanel>
        </SheetContext>
      </aside>
    </>
  );
}

/**
 * A page of one main column with a column at its right, which stays empty while it has no side and no panel. A
 * panel shows in place of the right column. A narrow page leaves out the right column, and the panel covers the page. A phone shows the panel as a sheet, or over the
 * whole screen with phonePage.
 */
export function Columns({
  side,
  panel,
  phonePage = false,
  fillPanel = false,
  children,
}: {
  side?: ReactNode;
  panel?: ReactNode;
  phonePage?: boolean;
  /** The panel takes the full height of the window, not the height of its content. */
  fillPanel?: boolean;
  children: ReactNode;
}) {
  return (
    <div className="@container flex min-h-0 flex-1 flex-col">
      <div className="flex min-h-0 flex-1 items-start gap-4">
        <div className="flex w-full min-w-0 flex-1 flex-col">{children}</div>
        {panel ? (
          <PanelAside
            page={phonePage}
            className={cx(
                'fixed inset-x-0 bottom-0 z-50 flex flex-col sm:inset-x-auto sm:top-4 sm:right-4 sm:bottom-4 sm:max-h-[calc(100dvh-32px)] sm:w-[384px] @min-[820px]:sticky @min-[820px]:inset-auto @min-[820px]:top-0 @min-[820px]:z-auto @min-[820px]:max-h-[calc(100dvh-100px)] @min-[820px]:w-[clamp(384px,calc((100%-16px)/3),480px)] @min-[820px]:shrink-0',
                phonePage
                  ? 'max-sm:top-0 max-sm:bg-surface max-sm:pt-[env(safe-area-inset-top)] max-sm:pb-[env(safe-area-inset-bottom)]'
                  : 'max-h-[calc(100dvh-32px)]',
                fillPanel && 'sm:h-[calc(100dvh-32px)] @min-[820px]:h-[calc(100dvh-100px)]',
              )}
          >
            {panel}
          </PanelAside>
        ) : side ? (
          <aside
            aria-label="Side"
            className="sticky top-0 hidden max-h-[calc(100dvh-100px)] w-[clamp(384px,calc((100%-16px)/3),480px)] shrink-0 flex-col @min-[820px]:flex"
          >
            {side}
          </aside>
        ) : (
          <div aria-hidden="true" className="hidden w-[clamp(384px,calc((100%-16px)/3),480px)] shrink-0 @min-[820px]:block" />
        )}
      </div>
    </div>
  );
}

/** A side panel: a close button and a title over children, which scroll. A panel with a Done button is a DonePanel. */
export function Panel({
  title,
  onClose,
  onBack,
  menu,
  footer,
  busy = false,
  children,
}: {
  title: string;
  /** Null has no close button, for a panel that belongs to the page. */
  onClose: (() => void) | null;
  /** Shows a back arrow in place of the close button. */
  onBack?: () => void;
  /** The items of a "…" button at the right of the title. */
  menu?: MenuItem[];
  /** Stays under the children while they scroll. */
  footer?: ReactNode;
  /** An action runs: the children take no input, and nothing closes the panel. */
  busy?: boolean;
  children?: ReactNode;
}) {
  return (
    <PanelShell
      title={title}
      onClose={onClose}
      onLeave={onBack}
      head={onBack ? 'back' : 'close'}
      menu={menu}
      footer={footer}
      busy={busy}
    >
      {children}
    </PanelShell>
  );
}

/** A panel that ends with a Done button. Done is its only way out: it has no close or back button. */
export function DonePanel({
  title = '',
  onDone,
  onDismiss,
  error,
  children,
}: {
  title?: string;
  /** Null dims the Done button. */
  onDone: (() => void) | null;
  /** What Escape and a tap outside the sheet do. Undefined does onDone. */
  onDismiss?: () => void;
  /** Shows above the Done button. */
  error?: string | null;
  children?: ReactNode;
}) {
  const dismiss = onDismiss ?? onDone;
  return (
    <PanelShell
      title={title}
      onClose={dismiss}
      onLeave={undefined}
      head="none"
      footer={
        <>
          <FormError error={error} />
          <Button label="Done" onClick={onDone} />
        </>
      }
    >
      {children}
    </PanelShell>
  );
}

function PanelShell({
  title,
  onClose,
  onLeave,
  head,
  menu,
  footer,
  busy = false,
  children,
}: {
  title: string;
  onClose: (() => void) | null;
  /** What Escape and the back arrow do in place of onClose. */
  onLeave: (() => void) | undefined;
  head: 'close' | 'back' | 'none';
  menu?: MenuItem[];
  footer?: ReactNode;
  busy?: boolean;
  children?: ReactNode;
}) {
  const sheet = useContext(SheetContext);
  useEffect(() => {
    sheet?.setCloser(onClose && !busy ? onClose : null);
    return () => sheet?.setCloser(null);
  });
  useEffect(() => {
    sheet?.reopen();
  }, [sheet]);
  const close = onClose && sheet ? sheet.close : onClose;
  const leave = onLeave ?? close;
  useEffect(() => {
    if (!leave || busy) {
      return;
    }
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && leave();
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [leave, busy]);
  const place = useContext(PlaceOfPanel);
  return (
    <section
      aria-label={title}
      className={cx(
        'flex max-h-full min-h-0 flex-col overflow-hidden rounded-t-[20px] bg-surface sm:rounded-[20px]',
        place === 'page' && 'max-sm:flex-1 max-sm:rounded-none',
      )}
    >
      {place === 'sheet' && <div className="mx-auto mt-2 h-[5px] w-9 shrink-0 rounded-[3px] bg-line sm:hidden" />}
      <div className="flex shrink-0 items-center px-5 py-4">
        {leave && head !== 'none' ? (
          <div className={cx(busy && 'opacity-45')}>
            <RoundButton
              icon={head === 'back' ? 'arrowLeft' : 'x'}
              label={head === 'back' ? 'Back' : 'Close'}
              iconSize={16}
              onCard
              onClick={busy ? null : leave}
            />
          </div>
        ) : (
          <span className="size-11 shrink-0" />
        )}
        <h2 className="line-clamp-3 min-w-0 flex-1 px-3 text-center text-[18px] leading-[1.25] font-medium">{title}</h2>
        {menu && !busy ? <MenuButton label="More actions" items={menu} onCard /> : <span className="size-11 shrink-0" />}
      </div>
      <div
        data-sheet-scroll
        className={cx('flex min-h-0 flex-1 flex-col overflow-y-auto px-5 pb-5 *:shrink-0', busy && 'pointer-events-none')}
        inert={busy}
      >
        {children}
      </div>
      {footer && <div className="shrink-0 px-5 pb-5">{footer}</div>}
    </section>
  );
}

/** A tool page: a head with a back button, the title and round buttons, then cards. Panels open beside it. */
export function ToolPage({
  title,
  titleLines,
  back = true,
  onBack,
  actions,
  search,
  filter,
  pills = [],
  tabs,
  side,
  panel,
  phonePage,
  head = true,
  children,
}: {
  title: string;
  /** The most lines of the title. One line shrinks to fit. */
  titleLines?: Lines;
  /** False for a tab page, which has no way back. */
  back?: boolean;
  /** Where the back button goes. Null goes back in the history. */
  onBack?: () => void;
  /** Round buttons at the right of the title. */
  actions?: ReactNode;
  search?: Search;
  /** The items of the filter button. */
  filter?: MenuItem[];
  pills?: Pill[];
  /** Tabs under the head. */
  tabs?: ReactNode;
  /** The right column while no panel is open. */
  side?: ReactNode;
  panel?: ReactNode;
  /** A phone shows the panel over the whole screen, not as a sheet. */
  phonePage?: boolean;
  /** False leaves out the title row, for a page under the chain header. */
  head?: boolean;
  children: ReactNode;
}) {
  const historyBack = useBack();
  const [searching, setSearching] = useState(search !== undefined && search.query !== '');
  return (
    <Columns side={side} panel={panel} phonePage={phonePage}>
      {head && (
        <PageHead
          title={title}
          titleLines={titleLines}
          onBack={back ? (onBack ?? historyBack) : undefined}
          actions={
            <>
              {search && (
                <RoundButton
                  icon="search"
                  label="Search"
                  onClick={() => {
                    if (searching) {
                      search.onQuery('');
                    }
                    setSearching(!searching);
                  }}
                />
              )}
              {filter && <MenuButton icon="menu" label="Filter" items={filter} />}
              {actions}
            </>
          }
        />
      )}
      {searching && search && (
        <div className="pb-4">
          <Field
            value={search.query}
            onChange={search.onQuery}
            placeholder={search.placeholder}
            onSubmit={search.onSubmit}
            onCard={false}
            autoFocus
          />
        </div>
      )}
      {pills.length > 0 && (
        <div className="flex flex-wrap gap-2 pb-4">
          {pills.map((p) => (
            <FilterPill key={p.label} label={p.label} onClear={p.onClear} />
          ))}
        </div>
      )}
      {tabs && <div className="pb-4">{tabs}</div>}
      <div className="flex flex-col gap-4">{children}</div>
    </Columns>
  );
}

/** A card of rows: a title, an error, skeleton rows while it loads, a grey line while it has no rows. */
export function ListCard({
  title,
  trailing,
  top,
  error,
  loading,
  empty,
  note,
  children,
}: {
  title?: string;
  /** Shows at the right of the title. */
  trailing?: ReactNode;
  /** Shows under the title. */
  top?: ReactNode;
  error?: string | null;
  /** Non-null shows skeleton rows with this label. */
  loading?: string | null;
  /** Shows in place of the rows while there are none. */
  empty: string;
  /** What the list leaves out, under the rows. */
  note?: ReactNode;
  children: ReactNode[];
}) {
  return (
    <section className="rounded-[20px] bg-surface p-5">
      {(title !== undefined || trailing) && (
        <div className="pb-2">
          <CardHead title={title ?? ''} trailing={trailing} />
        </div>
      )}
      {top}
      <CardError error={error} />
      {loading ? (
        <SkeletonRows label={loading} />
      ) : children.length === 0 ? (
        !error && <Empty>{empty}</Empty>
      ) : (
        <ul aria-label={title} className="flex flex-col">
          {children.map((child, i) => (
            <li key={isValidElement(child) && child.key !== null ? child.key : i}>{child}</li>
          ))}
        </ul>
      )}
      {note && <div className="py-2 text-center text-[14px]">{note}</div>}
    </section>
  );
}

/** Calls onNearEnd while the user scrolls near the end of the page, for a list that loads more. */
export function NearEnd({ onNearEnd }: { onNearEnd: () => void }) {
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const el = ref.current;
    if (!el) {
      return;
    }
    const seen = new IntersectionObserver((entries) => entries.some((e) => e.isIntersecting) && onNearEnd(), {
      rootMargin: '600px',
    });
    seen.observe(el);
    return () => seen.disconnect();
  }, [onNearEnd]);
  return <div ref={ref} />;
}
