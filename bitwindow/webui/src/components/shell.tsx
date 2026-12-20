'use client';

import Link from 'next/link';
import { usePathname, useRouter, useSearchParams } from 'next/navigation';
import { type ReactNode, Suspense, useEffect, useState, useSyncExternalStore } from 'react';
import { ConsolidationProvider } from '@/components/consolidation-store';
import { NewBlockButton } from '@/components/mining-regtest';
import { MiningProvider } from '@/components/mining-store';
import { ChainIcon, L1Icon } from '@/components/chain-icon';
import { CaretDownIcon, GearIcon, HouseIcon, SignalIcon, TelegramIcon, WalletIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { networkPath, PeerCount } from '@/components/network';
import { NotificationBell, NotificationToasts, useNotificationStream } from '@/components/notifications';
import { createWalletPath } from '@/components/create-wallet';
import { ImportDescriptorDialog } from '@/components/import-descriptor-dialog';
import { menuEntries, telegramUrl, useNetworkFacts } from '@/components/more';
import { BackBar, PhoneTabBar, pageTitle, useHistoryDepth } from '@/components/phone-shell';
import { generateWalletPath, NoWalletCard, pasteSeedPath } from '@/components/no-wallet';
import { SwitchWalletDialog } from '@/components/switch-wallet-dialog';
import { cx, InlineError, Menu, StatusDot } from '@/components/ui';
import {
  ChangePasswordDialog,
  EncryptWalletDialog,
  LockWalletDialog,
  RemoveEncryptionDialog,
  UnlockWallet,
} from '@/components/wallet-encryption';
import type { BinaryStatusMsg } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { checksPath } from '@/lib/checks';
import { explorerPath } from '@/lib/explorer';
import { formatCoin } from '@/lib/format';
import { useMiningKind } from '@/lib/mining-queries';
import { usePrice } from '@/lib/overview-queries';
import { barPrice } from '@/lib/price';
import { usePhone } from '@/lib/phone';
import { morePath, type PhoneTab, phoneTab } from '@/lib/phone-shell';
import {
  useBalance,
  useBalanceStream,
  useBinariesStream,
  useNetwork,
  useSyncStream,
  useWalletStatus,
  useWallets,
} from '@/lib/queries';
import { useSignOut } from '@/lib/rpc';
import { chainPath, chainTitle, l1Connected, railChains, sidechainsOnNetwork } from '@/lib/sidechains';
import { timestampsPath } from '@/lib/timestamps';
import { parseTruthcoinTab, truthcoinNavTab, truthcoinPath, truthcoinTabs } from '@/lib/truthcoin';
import { hasSession, subscribeSession } from '@/lib/token';

const l1Binaries = ['bitcoind', 'enforcer'];

type Chain = 'overview' | 'l1' | 'chain' | 'settings';

function chainOf(path: string): Chain {
  if (path.startsWith('/overview')) {
    return 'overview';
  }
  if (path.startsWith('/settings')) {
    return 'settings';
  }
  return path.startsWith('/chain') ? 'chain' : 'l1';
}

export function Shell({ children }: { children: ReactNode }) {
  const router = useRouter();
  const signedIn = useSyncExternalStore(subscribeSession, hasSession, () => null);
  useEffect(() => {
    if (signedIn === false) {
      router.replace('/login');
    }
  }, [signedIn, router]);
  if (!signedIn) {
    return <div className="h-screen bg-canvas" />;
  }
  return (
    <Suspense>
      <SignedInShell>{children}</SignedInShell>
    </Suspense>
  );
}

function SignedInShell({ children }: { children: ReactNode }) {
  const path = usePathname();
  const chain = chainOf(path);
  const params = useSearchParams();
  const chainName = chain === 'chain' ? (params.get('name') ?? '') : '';
  const phone = usePhone();
  const depth = useHistoryDepth(path);
  useBalanceStream();
  useSyncStream();
  const { binaries, error: binariesError } = useBinariesStream();
  useNotificationStream();
  const content = (
    <ConsolidationProvider>
      <WalletGate path={path}>{children}</WalletGate>
    </ConsolidationProvider>
  );
  const tab = phone ? phoneTab(path, params.get('tab')) : null;
  const chainBinary = binaries?.find((b) => b.name === chainName);
  const title = path === '/chain' ? (chainBinary ? chainTitle(chainBinary) : chainName) : pageTitle(path);
  return (
    <MiningProvider>
      <div className="flex h-screen flex-col overflow-hidden bg-canvas">
        <div className="flex min-h-0 flex-1">
          {!phone && <Rail chain={chain} chainName={chainName} binaries={binaries} />}
          <div className="flex min-w-0 flex-1 flex-col">
            {phone && (tab === null ? <BackBar path={path} title={title} depth={depth} /> : <PhoneTop tab={tab} />)}
            {phone ? (
              tab === 'wallet' && <TopNav chain="l1" chainName="" chainTab={null} path={path} />
            ) : (
              <TopNav chain={chain} chainName={chainName} chainTab={params.get('tab')} path={path} />
            )}
            <main className="flex min-h-0 flex-1 flex-col gap-3 overflow-auto p-3">{content}</main>
            {tab !== null && <PhoneTabBar tab={tab} chain={chainName} binaries={binaries} />}
          </div>
        </div>
        <StatusBar binaries={binaries} binariesError={binariesError} />
      </div>
      <NotificationToasts />
    </MiningProvider>
  );
}

function PhoneTop({ tab }: { tab: PhoneTab }) {
  if (tab === 'more') {
    return null;
  }
  return (
    <header className={cx('flex h-12 shrink-0 items-center justify-between gap-2 px-3', tab !== 'wallet' && 'border-b border-line')}>
      <WalletMenu phone />
      <div className="flex shrink-0 items-center gap-3">
        <NetworkMenu phone />
        <NotificationBell />
      </div>
    </header>
  );
}

function PickerChip({ label, text, onClick }: { label: string; text: string; onClick: () => void }) {
  return (
    <button
      type="button"
      aria-label={label}
      className="flex h-8 min-w-0 items-center gap-1.5 rounded-card border border-line bg-surface px-2.5 text-[13px] text-ink"
      onClick={onClick}
    >
      <span className="truncate">{text}</span>
      <CaretDownIcon size={12} className="shrink-0 text-ink-2" />
    </button>
  );
}

/** Shows the unlock page while the wallet is locked, and the no wallet card while drivechaind has none. */
export function WalletGate({ path, children }: { path: string; children: ReactNode }) {
  const status = useWalletStatus();
  const state = status.data?.state;
  if (status.error) {
    return <InlineError>{errorText(status.error)}</InlineError>;
  }
  if (state === undefined) {
    return null;
  }
  if (path === morePath) {
    return children;
  }
  if (state === WalletState.LOCKED) {
    return <UnlockWallet />;
  }
  if (state === WalletState.NO_WALLET && (!path.startsWith('/wallet/') || path.startsWith(createWalletPath))) {
    return <NoWalletCard />;
  }
  return children;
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

function Rail({ chain, chainName, binaries }: { chain: Chain; chainName: string; binaries: BinaryStatusMsg[] | null }) {
  const network = useNetwork();
  const chains = railChains(binaries, chainName).yours;
  return (
    <nav aria-label="Chains" className="flex w-[60px] shrink-0 flex-col items-center gap-3 border-r border-line py-3">
      <WalletMenu phone={false} />
      <RailDivider />
      <RailButton label="Overview" href="/overview" selected={chain === 'overview'}>
        <HouseIcon size={18} />
      </RailButton>
      <RailDivider />
      <RailButton label="L1" href="/" selected={chain === 'l1'} dot={l1Connected(binaries)}>
        <L1Icon symbol={network.ticker.symbol} />
      </RailButton>
      {chains.length > 0 && <RailDivider />}
      {chains.map((b) => (
        <RailButton
          key={b.name}
          label={chainTitle(b)}
          href={chainPath(b.name)}
          selected={chain === 'chain' && chainName === b.name}
          dot={b.connected}
        >
          <ChainIcon name={b.name} />
        </RailButton>
      ))}
      <div className="flex-1" />
      <RailDivider />
      <NetworkMenu phone={false} />
    </nav>
  );
}

type WalletDialog = 'encrypt' | 'change' | 'remove' | 'lock' | 'import';

function WalletMenu({ phone }: { phone: boolean }) {
  const router = useRouter();
  const wallets = useWallets();
  const status = useWalletStatus();
  const [target, setTarget] = useState<{ id: string; name: string } | null>(null);
  const [dialog, setDialog] = useState<WalletDialog | null>(null);
  const list = wallets.data?.wallets ?? [];
  const activeId = wallets.data?.activeWalletId;
  const active = list.find((w) => w.id === activeId);
  const encrypted = status.data?.encrypted === true;
  const unlocked = status.data?.state === WalletState.UNLOCKED;
  const items = list.map((w) => ({
    label: w.name || w.id,
    checked: w.id === activeId,
    onSelect: () => {
      if (w.id !== activeId) {
        setTarget({ id: w.id, name: w.name || w.id });
      }
    },
  }));
  if (unlocked && encrypted) {
    items.push(
      { label: 'Create new wallet', checked: false, onSelect: () => router.push(createWalletPath) },
      { label: 'Generate wallet', checked: false, onSelect: () => router.push(generateWalletPath) },
      { label: 'Paste seed phrase', checked: false, onSelect: () => router.push(pasteSeedPath) },
      { label: 'Import descriptor', checked: false, onSelect: () => setDialog('import') },
    );
  }
  if (unlocked && !encrypted) {
    items.push({ label: 'Encrypt Wallet', checked: false, onSelect: () => setDialog('encrypt') });
  }
  if (unlocked && encrypted) {
    items.push(
      { label: 'Lock Wallet', checked: false, onSelect: () => setDialog('lock') },
      { label: 'Change Password', checked: false, onSelect: () => setDialog('change') },
      { label: 'Remove Encryption', checked: false, onSelect: () => setDialog('remove') },
    );
  }
  const close = () => setDialog(null);
  return (
    <>
      <Menu
        align="left"
        className={
          phone ? 'min-w-0' : '[&>[role=menu]]:top-0 [&>[role=menu]]:left-full [&>[role=menu]]:mt-0 [&>[role=menu]]:ml-2'
        }
        items={items}
        trigger={(toggle) =>
          phone ? (
            <PickerChip
              label="Wallets"
              text={active ? active.name || active.id : '…'}
              onClick={() => {
                void status.refetch();
                toggle();
              }}
            />
          ) : (
            <RailButton
              label="Wallets"
              selected
              onClick={() => {
                void status.refetch();
                toggle();
              }}
            >
              <WalletIcon size={18} />
            </RailButton>
          )
        }
      />
      {target && (
        <SwitchWalletDialog from={active ? active.name || active.id : ''} to={target} onClose={() => setTarget(null)} />
      )}
      {dialog === 'encrypt' && <EncryptWalletDialog onClose={close} />}
      {dialog === 'change' && <ChangePasswordDialog onClose={close} />}
      {dialog === 'remove' && <RemoveEncryptionDialog onClose={close} />}
      {dialog === 'lock' && <LockWalletDialog onClose={close} />}
      {dialog === 'import' && <ImportDescriptorDialog onClose={close} />}
    </>
  );
}

function NetworkMenu({ phone }: { phone: boolean }) {
  const facts = useNetworkFacts();
  const [open, setOpen] = useState(false);
  return (
    <div className="relative min-w-0">
      {phone ? (
        <button
          type="button"
          aria-label="Network"
          className="flex h-[30px] w-[30px] items-center justify-center rounded-card border border-line bg-surface text-ink"
          onClick={() => setOpen(!open)}
        >
          <SignalIcon size={16} />
        </button>
      ) : (
        <RailButton label="Network" selected onClick={() => setOpen(!open)}>
          <SignalIcon size={16} />
        </RailButton>
      )}
      {open && (
        <div
          className={cx(
            'absolute z-30 flex w-[240px] flex-col gap-2 rounded-card border border-line bg-surface p-3 text-[13px] shadow-[0_4px_16px_rgba(0,0,0,0.08)]',
            phone ? 'top-full right-0 mt-1' : 'bottom-0 left-full ml-2',
          )}
        >
          {facts.map((f) => (
            <div key={f.label} className="flex justify-between gap-6">
              <span className="text-ink-2">{f.label}</span>
              <span className="font-semibold">{f.value}</span>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

function TopNav({ chain, chainName, chainTab, path }: { chain: Chain; chainName: string; chainTab: string | null; path: string }) {
  const signOut = useSignOut();
  const router = useRouter();
  const network = useNetwork();
  const phone = usePhone();
  const mining = useMiningKind() != null;
  const tabs =
    chain === 'l1'
      ? [
          { label: 'Overview', href: '/', active: path === '/' },
          {
            label: 'Send/Receive',
            href: '/send',
            active: ['/send', '/receive', checksPath, timestampsPath].includes(path),
          },
          { label: 'UTXOs', href: '/utxos', active: path === '/utxos' },
          ...(sidechainsOnNetwork(network.id)
            ? [{ label: 'Sidechains', href: '/sidechains', active: path.startsWith('/sidechains') }]
            : []),
          { label: 'Network', href: networkPath, active: path === networkPath },
          { label: 'Block Explorer', href: explorerPath, active: path === explorerPath },
          ...(mining ? [{ label: 'Mining', href: '/mining', active: path === '/mining' }] : []),
          { label: 'Pools', href: '/pools', active: path === '/pools' },
          { label: 'Logs', href: '/logs', active: path === '/logs' },
          { label: 'Console', href: '/console', active: path === '/console' },
        ]
      : chain === 'chain' && chainName === 'truthcoin'
        ? truthcoinTabs.map((t) => ({ label: t.label, href: truthcoinPath(t.tab), active: truthcoinNavTab(parseTruthcoinTab(chainTab)) === t.tab }))
        : chain === 'chain'
          ? [{ label: 'Overview', href: chainPath(chainName), active: true }]
          : chain === 'settings'
            ? [{ label: 'Settings', href: '/settings', active: true }]
            : [{ label: 'Overview', href: '/overview', active: true }];
  return (
    <header className="flex h-10 shrink-0 items-center gap-[30px] border-b border-line pr-4 pl-[17px]">
      <div className="flex h-full min-w-0 items-center gap-[30px] overflow-x-auto [scrollbar-width:none]">
        {tabs.map((tab) => (
          <Link
            key={tab.href}
            href={tab.href}
            className={cx(
              'relative flex h-full shrink-0 items-center text-[14px] whitespace-nowrap',
              tab.active ? 'text-ink' : 'text-ink-2 hover:text-ink',
            )}
          >
            {tab.label}
            {tab.active && <span className="absolute right-0 bottom-[9px] left-0 h-[2px] rounded-full bg-accent/60" />}
          </Link>
        ))}
      </div>
      {!phone && (
        <>
          <Menu
            align="left"
            items={menuEntries
              .filter((e) => !e.external)
              .map((e) => ({
                label: e.label,
                onSelect: () => {
                  if (e.href) {
                    router.push(e.href);
                  } else {
                    void signOut().catch(() => {});
                  }
                },
              }))}
            trigger={(toggle) => (
              <button type="button" aria-label="Settings" className="-m-2 flex shrink-0 p-2 text-ink-2 hover:text-ink" onClick={toggle}>
                <GearIcon size={18} />
              </button>
            )}
          />
          <div className="flex-1" />
          <div className="flex shrink-0 items-center gap-5">
            <a
              href={telegramUrl}
              aria-label="Telegram"
              target="_blank"
              rel="noopener noreferrer"
              className="-m-2 flex shrink-0 items-center gap-2 p-2 text-[14px] text-ink-2 hover:text-ink"
            >
              <TelegramIcon size={16} />
              <span className="hidden sm:inline">Telegram</span>
            </a>
            <NotificationBell />
          </div>
        </>
      )}
    </header>
  );
}

/** The USD price of the coin, such as "ECX $18.21". Hidden while no price is known. */
function BarPrice() {
  const { price, symbol } = usePrice();
  const text = barPrice(price, symbol);
  return text === null ? null : <span className="hidden shrink-0 whitespace-nowrap sm:inline">{text}</span>;
}

function StatusBar({ binaries, binariesError }: { binaries: BinaryStatusMsg[] | null; binariesError: string | null }) {
  const network = useNetwork();
  const balance = useBalance();
  const phone = usePhone();
  const watched = (b: BinaryStatusMsg) =>
    l1Binaries.includes(b.name) || (b.chainLayer === 2 && (b.running || b.initializing));
  const down = (binaries ?? []).filter((b) => watched(b) && !b.connected);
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
    <footer
      className={cx(
        'flex shrink-0 items-center gap-2 border-t border-line px-2 text-[13px] text-ink-2',
        phone ? 'h-[calc(2rem+env(safe-area-inset-bottom))] pb-[env(safe-area-inset-bottom)]' : 'h-8',
      )}
    >
      <StatusDot tone={balance.data?.error ? 'error' : 'success'} />
      <span className="truncate">
        {balance.data?.error ? 'Balance unavailable' : sats === undefined ? '…' : formatCoin(sats, network.ticker.symbol)}
      </span>
      <div className="flex-1" />
      <BarPrice />
      <NewBlockButton />
      <PeerCount />
      <StatusDot tone={status.tone} />
      <span className="truncate">{status.text}</span>
    </footer>
  );
}
