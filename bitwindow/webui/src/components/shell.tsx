'use client';

import Link from 'next/link';
import { usePathname, useRouter } from 'next/navigation';
import { useEffect, useState, useSyncExternalStore, type ReactNode } from 'react';
import { AuthService } from '@/gen/localauth/v1/auth_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { SidechainType, type BinaryStatusMsg } from '@/gen/orchestrator/v1/orchestrator_pb';
import { BitcoinIcon, ECashIcon, GearIcon, LightningIcon, SignalIcon, TelegramIcon, WalletIcon } from '@/components/icons';
import { Menu, StatusDot, cx } from '@/components/ui';
import { formatCoin } from '@/lib/format';
import {
  useBalance,
  useBalanceStream,
  useBinariesStream,
  useNetwork,
  useSync,
  useSyncStream,
  useWallets,
} from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { clearToken, hasToken, subscribeToken } from '@/lib/token';
import { useQueryClient } from '@tanstack/react-query';

const telegramUrl = 'https://t.me/DcInsiders';
const watchedBinaries = ['bitcoind', 'enforcer', 'thunder'];

type Chain = 'l1' | 'thunder';

function chainOf(path: string): Chain {
  return path.startsWith('/thunder') ? 'thunder' : 'l1';
}

function connected(binaries: BinaryStatusMsg[] | null, name: string): boolean {
  return binaries?.find((b) => b.name === name)?.connected ?? false;
}

export function Shell({ children }: { children: ReactNode }) {
  const router = useRouter();
  const signedIn = useSyncExternalStore(subscribeToken, hasToken, () => null);
  useEffect(() => {
    if (signedIn === false) {
      router.replace('/login');
    }
  }, [signedIn, router]);
  if (!signedIn) {
    return <div className="h-screen bg-canvas" />;
  }
  return <SignedInShell>{children}</SignedInShell>;
}

function SignedInShell({ children }: { children: ReactNode }) {
  const path = usePathname();
  const chain = chainOf(path);
  useBalanceStream();
  useSyncStream();
  const { binaries, error: binariesError } = useBinariesStream();
  return (
    <div className="flex h-screen flex-col overflow-hidden bg-canvas">
      <div className="flex min-h-0 flex-1">
        <Rail chain={chain} binaries={binaries} />
        <div className="flex min-w-0 flex-1 flex-col">
          <TopNav chain={chain} path={path} />
          <main className="flex min-h-0 flex-1 flex-col gap-3 overflow-auto p-3">{children}</main>
        </div>
      </div>
      <StatusBar binaries={binaries} binariesError={binariesError} />
    </div>
  );
}

function RailButton({
  label,
  href,
  selected,
  dot,
  onClick,
  children,
}: {
  label: string;
  href?: string;
  selected?: boolean;
  dot?: boolean;
  onClick?: () => void;
  children: ReactNode;
}) {
  const className = cx(
    'relative flex h-9 w-9 items-center justify-center rounded-card text-ink',
    selected ? 'border border-line bg-surface' : 'hover:bg-surface',
  );
  const inner = (
    <>
      {children}
      {dot !== undefined && (
        <span
          className={cx(
            'absolute -top-[2px] -right-[2px] h-[7px] w-[7px] rounded-full ring-2 ring-canvas',
            dot ? 'bg-positive' : 'bg-disabled',
          )}
        />
      )}
    </>
  );
  if (href) {
    return (
      <Link href={href} aria-label={label} title={label} className={className}>
        {inner}
      </Link>
    );
  }
  return (
    <button type="button" aria-label={label} title={label} className={className} onClick={onClick}>
      {inner}
    </button>
  );
}

function RailDivider() {
  return <div className="h-px w-6 bg-line" />;
}

function Rail({ chain, binaries }: { chain: Chain; binaries: BinaryStatusMsg[] | null }) {
  const network = useNetwork();
  const l1Up = connected(binaries, 'bitcoind') && connected(binaries, 'enforcer');
  return (
    <nav aria-label="Chains" className="flex w-[60px] shrink-0 flex-col items-center gap-3 border-r border-line py-3">
      <WalletMenu />
      <RailDivider />
      <RailButton label="L1" href="/" selected={chain === 'l1'} dot={l1Up}>
        {network.ticker.symbol === 'BTC' ? (
          <BitcoinIcon size={20} className="text-accent" />
        ) : (
          <ECashIcon size={20} className="text-ecash" />
        )}
      </RailButton>
      <RailDivider />
      <RailButton label="Thunder" href="/thunder" selected={chain === 'thunder'} dot={connected(binaries, 'thunder')}>
        <LightningIcon size={18} />
      </RailButton>
      <div className="flex-1" />
      <RailDivider />
      <NetworkMenu />
    </nav>
  );
}

function WalletMenu() {
  const wallets = useWallets();
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const [error, setError] = useState<string | null>(null);
  const items = (wallets.data?.wallets ?? []).map((w) => ({
    label: w.name || w.id,
    checked: w.id === wallets.data?.activeWalletId,
    onSelect: () => {
      if (w.id === wallets.data?.activeWalletId) {
        return;
      }
      setError(null);
      wallet
        .switchWallet({ walletId: w.id })
        .then(() => queryClient.invalidateQueries())
        .catch((err: unknown) => setError(err instanceof Error ? err.message : String(err)));
    },
  }));
  return (
    <div className="relative">
      <Menu
        align="left"
        className="[&>[role=menu]]:top-0 [&>[role=menu]]:left-full [&>[role=menu]]:mt-0 [&>[role=menu]]:ml-2"
        items={items}
        trigger={(toggle) => (
          <RailButton label="Wallets" selected onClick={toggle}>
            <WalletIcon size={18} />
          </RailButton>
        )}
      />
      {error && (
        <div
          role="alert"
          className="absolute top-0 left-full z-30 ml-2 w-[240px] rounded-card border border-line bg-surface p-3 text-[13px] text-negative"
        >
          {error}
        </div>
      )}
    </div>
  );
}

function NetworkMenu() {
  const network = useNetwork();
  const sync = useSync();
  const [open, setOpen] = useState(false);
  const status = sync.data;
  const thunder = status?.sidechains.find((s) => s.type === SidechainType.THUNDER)?.sync;
  const line = (label: string, value: string) => (
    <div className="flex justify-between gap-6">
      <span className="text-ink-2">{label}</span>
      <span className="font-semibold">{value}</span>
    </div>
  );
  const height = (s?: { blocks: number; headers: number; error: string }) =>
    !s ? '…' : s.error ? s.error : s.headers > s.blocks ? `${s.blocks} of ${s.headers}` : `${s.blocks}`;
  return (
    <div className="relative">
      <RailButton label="Network" selected onClick={() => setOpen(!open)}>
        <SignalIcon size={16} />
      </RailButton>
      {open && (
        <div className="absolute bottom-0 left-full z-30 ml-2 flex w-[240px] flex-col gap-2 rounded-card border border-line bg-surface p-3 text-[13px] shadow-[0_4px_16px_rgba(0,0,0,0.08)]">
          {line('Network', network.name || '…')}
          {line('L1 blocks', height(status?.mainchain))}
          {line('Enforcer blocks', height(status?.enforcer))}
          {line('Thunder blocks', thunder ? (thunder.error ? thunder.error : `${thunder.blocks}`) : '…')}
        </div>
      )}
    </div>
  );
}

function TopNav({ chain, path }: { chain: Chain; path: string }) {
  const router = useRouter();
  const queryClient = useQueryClient();
  const auth = useClient(AuthService);
  const tabs =
    chain === 'l1'
      ? [
          { label: 'Overview', href: '/', active: path === '/' },
          { label: 'Send/Receive', href: '/send', active: path === '/send' || path === '/receive' },
        ]
      : [{ label: 'Overview', href: '/thunder', active: path.startsWith('/thunder') }];
  return (
    <header className="flex h-10 shrink-0 items-center gap-[30px] border-b border-line pr-4 pl-[17px]">
      {tabs.map((tab) => (
        <Link
          key={tab.href}
          href={tab.href}
          className={cx(
            'relative flex h-full items-center text-[14px]',
            tab.active ? 'text-ink' : 'text-ink-2 hover:text-ink',
          )}
        >
          {tab.label}
          {tab.active && <span className="absolute right-0 bottom-[9px] left-0 h-[2px] rounded-full bg-accent/60" />}
        </Link>
      ))}
      <Menu
        align="left"
        items={[
          {
            label: 'Sign out',
            onSelect: () => {
              const end = () => {
                clearToken();
                queryClient.clear();
                router.replace('/login');
              };
              void auth.logout({}).then(end, end);
            },
          },
        ]}
        trigger={(toggle) => (
          <button type="button" aria-label="Settings" className="flex text-ink-2 hover:text-ink" onClick={toggle}>
            <GearIcon size={18} />
          </button>
        )}
      />
      <div className="flex-1" />
      <a
        href={telegramUrl}
        target="_blank"
        rel="noopener noreferrer"
        className="flex items-center gap-2 text-[14px] text-ink-2 hover:text-ink"
      >
        <TelegramIcon size={16} />
        Telegram
      </a>
    </header>
  );
}

function StatusBar({ binaries, binariesError }: { binaries: BinaryStatusMsg[] | null; binariesError: string | null }) {
  const network = useNetwork();
  const balance = useBalance();
  const down = (binaries ?? []).filter((b) => watchedBinaries.includes(b.name) && !b.connected);
  let status: { tone: 'success' | 'warning' | 'error'; text: string };
  if (binariesError) {
    status = { tone: 'error', text: binariesError };
  } else if (!binaries) {
    status = { tone: 'warning', text: 'Reading binaries' };
  } else if (down.length === 0) {
    status = { tone: 'success', text: 'All binaries connected' };
  } else {
    status = { tone: 'warning', text: `Waiting for ${down.map((b) => b.displayName || b.name).join(', ')}` };
  }
  const sats = balance.data?.balance?.confirmedSats;
  return (
    <footer className="flex h-8 shrink-0 items-center gap-2 border-t border-line px-2 text-[13px] text-ink-2">
      <StatusDot tone={balance.data?.error ? 'error' : 'success'} />
      <span>
        {balance.data?.error ? 'Balance unavailable' : sats === undefined ? '…' : formatCoin(sats, network.ticker.symbol)}
      </span>
      <div className="flex-1" />
      <StatusDot tone={status.tone} />
      <span className="truncate">{status.text}</span>
    </footer>
  );
}

