'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { type ReactNode, type RefObject, useCallback, useEffect, useId, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { ChainIcon, L1Icon } from '@/components/chain-icon';
import {
  CaretLeftIcon,
  CaretUpDownIcon,
  CheckIcon,
  DotsIcon,
  HouseIcon,
  StackIcon,
  WalletIcon,
} from '@/components/icons';
import { menuEntries } from '@/components/more';
import { cx } from '@/components/ui';
import type { BinaryStatusMsg } from '@/gen/orchestrator/v1/orchestrator_pb';
import { peerCountText } from '@/lib/network';
import { usePeerCount } from '@/lib/network-queries';
import { backPath, chainTabs, type PhoneTab } from '@/lib/phone-shell';
import { useNetwork } from '@/lib/queries';
import { chainPath, chainTitle, l1Connected, nodeStatus, railChains } from '@/lib/sidechains';

const tabIcons: Record<PhoneTab, typeof HouseIcon> = {
  overview: HouseIcon,
  wallet: WalletIcon,
  sidechains: StackIcon,
  more: DotsIcon,
  markets: StackIcon,
  portfolio: WalletIcon,
  voting: CheckIcon,
};

const pageTitles: Record<string, string> = {
  '/settings/conf': 'Conf Configurator',
  '/wallet/create': 'Create new wallet',
  '/wallet/generate': 'Generate wallet',
  '/wallet/paste-seed': 'Paste seed phrase',
};

/** The title of a page that is not a tab. */
export function pageTitle(path: string): string {
  const entry = menuEntries.find((e) => !e.external && e.href?.split('?')[0] === path);
  return entry?.label ?? pageTitles[path] ?? '';
}

const barSurface = 'border border-line bg-surface shadow-[0_4px_16px_rgba(0,0,0,0.08)]';

/** The floating tab bar of a phone, with the chain button at its left. The open chain is "" for L1. */
export function PhoneTabBar({
  tab,
  chain,
  binaries,
}: {
  tab: PhoneTab;
  chain: string;
  binaries: BinaryStatusMsg[] | null;
}) {
  const [sheet, setSheet] = useState(false);
  const closeSheet = useCallback(() => setSheet(false), []);
  return (
    <div className="mx-5 mb-2 flex h-16 shrink-0 gap-2">
      <ChainButton chain={chain} onClick={() => setSheet(true)} />
      <nav
        aria-label="Tabs"
        className={cx('flex min-w-0 flex-1 items-center justify-around rounded-full p-1', barSurface)}
      >
        {chainTabs(chain).map((t) => {
          const Icon = tabIcons[t.id];
          const active = t.id === tab;
          return (
            <Link
              key={t.id}
              href={t.href}
              aria-current={active ? 'page' : undefined}
              className={cx(
                'flex h-[52px] max-w-[80px] min-w-0 flex-1 flex-col items-center justify-center gap-0.5 rounded-[26px] text-[11px]',
                active ? 'bg-canvas font-semibold text-ink' : 'font-medium text-ink-2',
              )}
            >
              <Icon size={22} />
              {t.label}
            </Link>
          );
        })}
      </nav>
      {sheet && <ChainSheet chain={chain} binaries={binaries} onClose={closeSheet} />}
    </div>
  );
}

function UpDot() {
  return <span className="h-2 w-2 shrink-0 rounded-full bg-positive" />;
}

function ChainButton({ chain, onClick }: { chain: string; onClick: () => void }) {
  const network = useNetwork();
  return (
    <button
      type="button"
      aria-label="Chains"
      className={cx('flex h-16 w-16 shrink-0 items-center justify-center gap-[3px] rounded-full', barSurface)}
      onClick={onClick}
    >
      {chain === '' ? <L1Icon symbol={network.ticker.symbol} size={24} /> : <ChainIcon name={chain} size={24} />}
      <CaretUpDownIcon size={12} className="shrink-0 text-ink-2" />
    </button>
  );
}

function ChainRow({
  href,
  icon,
  name,
  detail,
  up,
  open,
  muted,
  onClose,
}: {
  href: string;
  icon: ReactNode;
  name: string;
  detail: string;
  up: boolean;
  open: boolean;
  muted?: boolean;
  onClose: () => void;
}) {
  return (
    <Link
      href={href}
      aria-current={open ? 'page' : undefined}
      className={cx('flex min-h-[56px] shrink-0 items-center gap-3 rounded-card px-3 py-2', open && 'bg-chip')}
      onClick={onClose}
    >
      <span
        className={cx(
          'flex h-9 w-9 shrink-0 items-center justify-center rounded-full border border-line bg-surface',
          muted && 'opacity-50',
        )}
      >
        {icon}
      </span>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className={cx('truncate text-[15px] font-semibold', muted ? 'text-ink-2' : 'text-ink')}>{name}</span>
        <span className="truncate text-[12px] text-ink-2">{detail}</span>
      </span>
      {up && <UpDot />}
      {open && <CheckIcon size={16} className="shrink-0 text-ink" />}
    </Link>
  );
}

function ChainHeading({ children }: { children: string }) {
  return <h3 className="px-3 pt-3 pb-1 text-[12px] font-semibold text-ink-2">{children}</h3>;
}

function ChainSheet({
  chain,
  binaries,
  onClose,
}: {
  chain: string;
  binaries: BinaryStatusMsg[] | null;
  onClose: () => void;
}) {
  const titleId = useId();
  const sheet = useRef<HTMLDivElement>(null);
  const network = useNetwork();
  const peers = usePeerCount();
  const { yours, others } = railChains(binaries, chain);
  useEffect(() => {
    const previous = document.activeElement as HTMLElement | null;
    sheet.current?.focus();
    const keyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        onClose();
      }
    };
    document.addEventListener('keydown', keyDown);
    return () => {
      document.removeEventListener('keydown', keyDown);
      previous?.focus();
    };
  }, [onClose]);
  const sidechainRow = (b: BinaryStatusMsg, installed: boolean) => (
    <ChainRow
      key={b.name}
      href={installed ? chainPath(b.name) : '/sidechains'}
      icon={<ChainIcon name={b.name} size={18} />}
      name={chainTitle(b)}
      detail={`Slot ${b.slot} · ${nodeStatus(b).label}`}
      up={b.connected}
      open={b.name === chain}
      muted={!installed}
      onClose={onClose}
    />
  );
  return createPortal(
    <div
      className="fixed inset-0 z-50 flex flex-col justify-end bg-scrim/30"
      onMouseDown={(e) => e.target === e.currentTarget && onClose()}
    >
      <div
        ref={sheet}
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        tabIndex={-1}
        className="flex max-h-[85vh] flex-col rounded-t-[24px] border border-b-0 border-line bg-surface pb-[calc(16px+env(safe-area-inset-bottom))] outline-none"
      >
        <button
          type="button"
          aria-label="Close"
          className="flex h-6 shrink-0 items-center justify-center"
          onClick={onClose}
        >
          <span className="h-1 w-9 rounded-full bg-line" />
        </button>
        <h2 id={titleId} className="shrink-0 px-4 pb-2 text-[18px] font-semibold">
          Chains
        </h2>
        <div className="flex min-h-0 flex-col overflow-y-auto px-2">
          <ChainRow
            href="/"
            icon={<L1Icon symbol={network.ticker.symbol} size={20} />}
            name={network.ticker.name}
            detail={peers === null ? 'L1' : `L1 · ${peerCountText(peers)}`}
            up={l1Connected(binaries)}
            open={chain === ''}
            onClose={onClose}
          />
          {yours.length > 0 && <ChainHeading>Your sidechains</ChainHeading>}
          {yours.map((b) => sidechainRow(b, true))}
          {others.length > 0 && <ChainHeading>Other sidechains</ChainHeading>}
          {others.map((b) => sidechainRow(b, false))}
        </div>
      </div>
    </div>,
    document.body,
  );
}

/** Counts the in-app history entries before the current page. */
export function useHistoryDepth(path: string): RefObject<number> {
  const entries = useRef([path]);
  const position = useRef(0);
  const popped = useRef(false);
  useEffect(() => {
    const onPop = () => {
      popped.current = true;
    };
    window.addEventListener('popstate', onPop);
    return () => window.removeEventListener('popstate', onPop);
  }, []);
  useEffect(() => {
    const i = position.current;
    if (path === entries.current[i]) {
      return;
    }
    const pop = popped.current;
    popped.current = false;
    if (pop && entries.current[i - 1] === path) {
      position.current = i - 1;
    } else if (pop && entries.current[i + 1] === path) {
      position.current = i + 1;
    } else {
      entries.current = [...entries.current.slice(0, i + 1), path];
      position.current = i + 1;
    }
  }, [path]);
  return position;
}

/** The top bar of a phone page that is not a tab: a back button and the page title. */
export function BackBar({ path, title, depth }: { path: string; title: string; depth: RefObject<number> }) {
  const router = useRouter();
  return (
    <header className="relative flex h-14 shrink-0 items-center justify-center px-14">
      <button
        type="button"
        aria-label="Back"
        className="absolute left-3 flex h-10 w-10 items-center justify-center rounded-full border border-line bg-surface text-ink"
        onClick={() => {
          if (depth.current > 0) {
            router.back();
          } else {
            router.replace(backPath(path));
          }
        }}
      >
        <CaretLeftIcon size={18} />
      </button>
      <span className="truncate text-[16px] font-semibold">{title}</span>
    </header>
  );
}
