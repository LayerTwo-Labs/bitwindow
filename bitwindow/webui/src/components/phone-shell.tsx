'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { type ReactNode, type RefObject, useCallback, useEffect, useRef, useState } from 'react';
import { BottomSheet } from '@/components/bottom-sheet';
import { ChainIcon, L1Icon } from '@/components/chain-icon';
import {
  ArrowsLeftRightIcon,
  CaretLeftIcon,
  CaretUpDownIcon,
  CheckIcon,
  DotsIcon,
  HouseIcon,
  PlusIcon,
  StackIcon,
  WalletIcon,
} from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { menuEntries } from '@/components/more';
import { Button, cx } from '@/components/ui';
import { type BinaryStatusMsg, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { peerCountText } from '@/lib/network';
import { usePeerCount } from '@/lib/network-queries';
import { usePhoneBackTop } from '@/lib/phone-back';
import { backPath, chainTabs, otherChainRow, type PhoneTab } from '@/lib/phone-shell';
import { useDownloadsStream, useNetwork, useSlots } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import {
  binaryTypeOf,
  chainPath,
  chainTitle,
  type DownloadProgress,
  l1Connected,
  nodeStatus,
  railChains,
} from '@/lib/sidechains';

const tabIcons: Record<PhoneTab, typeof HouseIcon> = {
  overview: HouseIcon,
  wallet: WalletIcon,
  sidechains: StackIcon,
  more: DotsIcon,
  markets: StackIcon,
  portfolio: WalletIcon,
  voting: CheckIcon,
  channels: ArrowsLeftRightIcon,
  create: PlusIcon,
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

function ChainRowBody({
  icon,
  name,
  detail,
  error,
  muted,
}: {
  icon: ReactNode;
  name: string;
  detail: string;
  error?: string | null;
  muted?: boolean;
}) {
  return (
    <>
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
        {error && <span className="line-clamp-2 text-[12px] text-negative">{error}</span>}
      </span>
    </>
  );
}

const chainRowClass = 'flex min-h-[56px] shrink-0 items-center gap-3 rounded-card px-3 py-2';

function ChainRow({
  href,
  icon,
  name,
  detail,
  up,
  open,
  onClose,
}: {
  href: string;
  icon: ReactNode;
  name: string;
  detail: string;
  up: boolean;
  open: boolean;
  onClose: () => void;
}) {
  return (
    <Link
      href={href}
      aria-current={open ? 'page' : undefined}
      className={cx(chainRowClass, open && 'bg-chip')}
      onClick={onClose}
    >
      <ChainRowBody icon={icon} name={name} detail={detail} />
      {up && <UpDot />}
      {open && <CheckIcon size={16} className="shrink-0 text-ink" />}
    </Link>
  );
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
    <div className={chainRowClass}>
      <ChainRowBody icon={<ChainIcon name={binary.name} size={18} />} name={name} detail={detail} error={error} muted />
      {action && (
        <Button
          variant="secondary"
          className="h-8 shrink-0 px-3"
          busy={busy}
          aria-label={`${action === 'download' ? 'Download' : 'Start'} ${name}`}
          onClick={() => void run()}
        >
          {action === 'download' ? 'Download' : 'Start'}
        </Button>
      )}
    </div>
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
  const network = useNetwork();
  const peers = usePeerCount();
  const downloads = useDownloadsStream();
  const slots = useSlots().data;
  const { yours, others } = railChains(binaries, chain, slots ? new Set(slots.keys()) : null);
  const download = (b: BinaryStatusMsg) => {
    const type = binaryTypeOf(b.name);
    return type === null ? undefined : downloads.get(type);
  };
  return (
    <BottomSheet title="Chains" onClose={onClose}>
      {(close) => (
        <>
          <ChainRow
            href="/"
            icon={<L1Icon symbol={network.ticker.symbol} size={20} />}
            name={network.ticker.name}
            detail={peers === null ? 'L1' : `L1 · ${peerCountText(peers)}`}
            up={l1Connected(binaries)}
            open={chain === ''}
            onClose={close}
          />
          {yours.length > 0 && <ChainHeading>Your sidechains</ChainHeading>}
          {yours.map((b) => (
            <ChainRow
              key={b.name}
              href={chainPath(b.name)}
              icon={<ChainIcon name={b.name} size={18} />}
              name={chainTitle(b)}
              detail={`Slot ${b.slot} · ${nodeStatus(b, undefined, download(b)).label}`}
              up={b.connected}
              open={b.name === chain}
              onClose={close}
            />
          ))}
          {others.length > 0 && <ChainHeading>Other sidechains</ChainHeading>}
          {others.map((b) => (
            <OtherChainRow key={b.name} binary={b} download={download(b)} />
          ))}
        </>
      )}
    </BottomSheet>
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
  const top = usePhoneBackTop();
  return (
    <header className="relative flex h-14 shrink-0 items-center justify-center px-14">
      <button
        type="button"
        aria-label="Back"
        disabled={top?.disabled}
        className="absolute left-3 flex h-10 w-10 items-center justify-center rounded-full border border-line bg-surface text-ink disabled:text-ink-2"
        onClick={() => {
          if (top?.back) {
            top.back();
          } else if (depth.current > 0) {
            router.back();
          } else {
            router.replace(backPath(path));
          }
        }}
      >
        <CaretLeftIcon size={18} />
      </button>
      <span className="truncate text-[16px] font-semibold">{top?.title ?? title}</span>
    </header>
  );
}
