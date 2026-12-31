'use client';

import { usePathname, useSearchParams } from 'next/navigation';
import { type ReactNode, Suspense, useCallback, useEffect, useState, useSyncExternalStore } from 'react';
import { ConsolidationProvider } from '@/components/consolidation-store';
import { createWalletPath } from '@/components/create-wallet';
import { ImportDescriptorStep } from '@/components/import-descriptor';
import { errorText } from '@/components/l1-overview';
import { MiningProvider } from '@/components/mining-store';
import { PanelLayer, StepLayer } from '@/components/modern/layer';
import {
  ChainPickerButton,
  ChainPickerSheet,
  NodeColumn,
  type NodeState,
  nodeState,
  PricePill,
  SearchDialog,
  SideNav,
  TabBar,
  TopBar,
  useSearchEntries,
  WalletTrigger,
} from '@/components/modern-shell';
import { generateWalletPath, NoWalletCard, pasteSeedPath } from '@/components/no-wallet';
import { NotificationBell, NotificationToasts, useNotificationStream } from '@/components/notifications';
import { PasskeyLanding, SessionFailed, SetUpPasskeyWallet } from '@/components/passkey-landing';
import { PriceColumn } from '@/components/price-page';
import { WalletAvatar } from '@/components/settings-wallet';
import { SwitchWalletDialog } from '@/components/switch-wallet-dialog';
import { cx, InlineError, Menu } from '@/components/ui';
import {
  ChangePasswordPanel,
  EncryptWalletPanel,
  RemoveEncryptionStep,
  UnlockWallet,
  useLockWallet,
} from '@/components/wallet-encryption';
import type { BinaryStatusMsg } from '@/gen/orchestrator/v1/orchestrator_pb';
import { type WalletMetadata, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useAppRouter, useSamePageScroll } from '@/lib/app-router';
import { ChainPickerContext } from '@/lib/chain-picker';
import { useTrackHistory } from '@/lib/history-depth';
import { publicMode, routeInMode, type WalletAction, walletActionInMode } from '@/lib/mode';
import {
  coversWindow,
  morePath,
  type NavPlace,
  navPlace,
  needsWallet,
  pricePath,
  pushedPage,
  warmPaths,
} from '@/lib/nav';
import { usePrefetchHomeReads } from '@/lib/overview-queries';
import { usePhone } from '@/lib/phone';
import {
  useBalanceStream,
  useBinariesStream,
  useNetwork,
  useSyncStream,
  useWalletStatus,
  useWallets,
} from '@/lib/queries';
import { usePublicSession } from '@/lib/rpc';
import { useShellLocked } from '@/lib/shell-lock';
import { sidechainsOnNetwork } from '@/lib/sidechains';
import { hasSession, subscribeSession } from '@/lib/token';

export function Shell({ children }: { children: ReactNode }) {
  return publicMode ? (
    <Suspense>
      <PublicShell>{children}</PublicShell>
    </Suspense>
  ) : (
    <NodeSessionGate>{children}</NodeSessionGate>
  );
}

function NodeSessionGate({ children }: { children: ReactNode }) {
  const router = useAppRouter();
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
      <NodeShell>{children}</NodeShell>
    </Suspense>
  );
}

function NodeShell({ children }: { children: ReactNode }) {
  const path = usePathname();
  useBalanceStream();
  useSyncStream();
  const { binaries, error } = useBinariesStream();
  useNotificationStream();
  const wallet = useNodeWallet();
  return (
    <MiningProvider>
      <ModernLayout
        path={path}
        binaries={binaries}
        state={nodeState(binaries, error)}
        walletName={wallet.name}
        walletAvatar={wallet.avatar}
        walletItems={wallet.items}
        walletSheet={wallet.sheet}
      >
        <ConsolidationProvider>
          <WalletGate path={path}>{children}</WalletGate>
        </ConsolidationProvider>
      </ModernLayout>
      {wallet.dialogs}
      <NotificationToasts />
    </MiningProvider>
  );
}

/** The passkey landing page while signed out, the frame of public mode after the passkey. */
function PublicShell({ children }: { children: ReactNode }) {
  const session = usePublicSession();
  const state = useSyncExternalStore(session.subscribe, session.snapshot, session.snapshot);
  const path = usePathname();
  const chainName = useSearchParams().get('name') ?? '';
  const router = useAppRouter();
  const shown = routeInMode(path, chainName);
  useEffect(() => {
    if (!shown) {
      router.replace('/');
    }
  }, [shown, router]);
  if (state.status === 'loading' || !shown) {
    return <div className="h-dvh bg-canvas" />;
  }
  if (state.status === 'failed') {
    return <SessionFailed error={errorText(state.error)} />;
  }
  if (state.status === 'signedOut') {
    return <PasskeyLanding />;
  }
  return <PublicFrame>{children}</PublicFrame>;
}

/** The frame of public mode: the server serves the chain, the browser wallet answers the wallet calls. */
function PublicFrame({ children }: { children: ReactNode }) {
  const path = usePathname();
  useWarmRoutes();
  usePrefetchHomeReads();
  useBalanceStream();
  useSyncStream();
  const { binaries, error } = useBinariesStream();
  const wallet = useNodeWallet();
  return (
    <MiningProvider>
      <ModernLayout
        path={path}
        binaries={binaries}
        state={nodeState(binaries, error)}
        walletName={wallet.name}
        walletAvatar={wallet.avatar}
        walletItems={wallet.items}
        walletSheet={wallet.sheet}
      >
        <WalletGate path={path}>{children}</WalletGate>
      </ModernLayout>
      {wallet.dialogs}
      <NotificationToasts />
    </MiningProvider>
  );
}

/** Loads the pages of the mode ahead, so a tap on a button that is not a link waits for no page fetch. */
function useWarmRoutes() {
  const router = useAppRouter();
  useEffect(() => {
    for (const path of warmPaths()) {
      router.prefetch(path);
    }
  }, [router]);
}

export type WalletItem = { label: string; checked?: boolean; onSelect: () => void };

/** The wallets of the phone chain picker. */
export type WalletSheet = {
  wallets: WalletMetadata[];
  activeWalletId: string;
  onSwitch: (wallet: WalletMetadata) => void;
  /** Null hides New Wallet. */
  onNew: (() => void) | null;
};

/**
 * The Modern frame of every page: the side nav and the top bar on a desktop, the header and the floating tab bar
 * on a phone. A pushed page that covers the window has no frame. The page keeps one place in the tree, so it stays
 * mounted when the width crosses the phone breakpoint.
 */
export function ModernLayout({
  path,
  binaries,
  state,
  walletName,
  walletAvatar,
  walletItems,
  walletSheet,
  children,
}: {
  path: string;
  binaries: BinaryStatusMsg[] | null;
  state: NodeState;
  walletName: string;
  walletAvatar: (size: number) => ReactNode;
  walletItems: WalletItem[];
  walletSheet: WalletSheet;
  children: ReactNode;
}) {
  const params = useSearchParams();
  useSamePageScroll(params.toString());
  const chainName = path === '/chain' ? (params.get('name') ?? '') : '';
  const place = navPlace(path, chainName, params.get(path === '/chain' ? 'tab' : 'view'));
  const phone = usePhone();
  const full = coversWindow(pushedPage(path, params.get('view')), phone);
  const locked = useShellLocked();
  useTrackHistory(path);
  const network = useNetwork();
  const sidechains = sidechainsOnNetwork(network.id);
  const entries = useSearchEntries(binaries, sidechains);
  const [search, setSearch] = useState(false);
  const [picker, setPicker] = useState(false);
  const openPicker = useCallback(() => setPicker(true), []);
  const [column, setColumn] = useState<'node' | 'price' | null>(null);
  const router = useAppRouter();
  const toggle = (next: 'node' | 'price') => setColumn(column === next ? null : next);
  const openPrice = publicMode ? () => (phone ? router.push(pricePath) : toggle('price')) : undefined;
  const walletMenu = (
    <Menu
      align="right"
      items={walletItems}
      trigger={(toggle) => <WalletTrigger name={walletName} avatar={walletAvatar(32)} onClick={toggle} />}
    />
  );
  return (
    <div className="flex h-dvh overflow-hidden bg-canvas">
      {!phone && !full && <SideNav place={place} binaries={binaries} sidechains={sidechains} locked={locked} />}
      <div className="mx-auto flex w-full max-w-[1584px] min-w-0 flex-1 flex-col">
        {full || (phone && locked) ? (
          phone && <div className="shrink-0 pt-[env(safe-area-inset-top)]" />
        ) : phone ? (
          <PhoneHeader place={place} binaries={binaries} walletName={walletName} onPicker={openPicker} onPrice={openPrice} />
        ) : (
          <TopBar
            locked={locked}
            state={state}
            wallet={walletMenu}
            nodeOpen={column === 'node'}
            onNode={() => toggle('node')}
            onPrice={openPrice}
            onSearch={() => setSearch(true)}
          />
        )}
        <div className="relative flex min-h-0 flex-1">
          <main
            className={cx(
              'flex min-h-0 min-w-0 flex-1 flex-col gap-4 overflow-auto px-4 pt-2 pb-6 sm:mb-6 sm:px-6 sm:pb-0',
              full ? 'sm:pt-6' : 'sm:pt-0',
              column && !phone && !full && 'sm:pr-4',
            )}
          >
            <ChainPickerContext.Provider value={phone ? openPicker : null}>{children}</ChainPickerContext.Provider>
          </main>
          {column === 'node' && !phone && !full && <NodeColumn onClose={() => setColumn(null)} />}
          {column === 'price' && !phone && !full && <PriceColumn />}
          {phone && (
            <div className="pointer-events-none absolute inset-x-0 bottom-0 h-6 bg-linear-to-t from-canvas to-transparent" />
          )}
        </div>
        {phone && !full && !locked && <TabBar place={place} sidechains={sidechains} onSearch={() => setSearch(true)} />}
      </div>
      {search && <SearchDialog entries={entries} onClose={() => setSearch(false)} />}
      {picker && (
        <ChainPickerSheet
          place={place}
          binaries={binaries}
          sidechains={sidechains}
          wallets={walletSheet.wallets}
          activeWalletId={walletSheet.activeWalletId}
          state={state}
          onSwitchWallet={walletSheet.onSwitch}
          onNewWallet={walletSheet.onNew}
          onClose={() => setPicker(false)}
        />
      )}
    </div>
  );
}

function PhoneHeader({
  place,
  binaries,
  walletName,
  onPicker,
  onPrice,
}: {
  place: NavPlace;
  binaries: BinaryStatusMsg[] | null;
  walletName: string;
  onPicker: () => void;
  onPrice?: () => void;
}) {
  return (
    <header className="flex shrink-0 items-center justify-between gap-3 px-4 pt-[max(8px,env(safe-area-inset-top))] pb-2">
      <ChainPickerButton place={place} binaries={binaries} walletName={walletName} onClick={onPicker} />
      <span className="flex shrink-0 items-center gap-2">
        <PricePill onClick={onPrice} />
        <NotificationBell />
      </span>
    </header>
  );
}

/** Shows the unlock step over the whole window while the wallet is locked, and the no wallet card on a wallet page while drivechaind has none. */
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
    return (
      <StepLayer>
        <UnlockWallet />
      </StepLayer>
    );
  }
  if (state === WalletState.NO_WALLET && publicMode) {
    return path === generateWalletPath || path === pasteSeedPath ? children : <SetUpPasskeyWallet />;
  }
  if (state === WalletState.NO_WALLET && needsWallet(path)) {
    return <NoWalletCard />;
  }
  return children;
}

type WalletDialog = 'encrypt' | 'change' | 'remove' | 'import';

/** The wallets of drivechaind and the actions of the wallet menu. */
function useNodeWallet(): {
  name: string;
  avatar: (size: number) => ReactNode;
  items: WalletItem[];
  sheet: WalletSheet;
  dialogs: ReactNode;
} {
  const router = useAppRouter();
  const wallets = useWallets();
  const status = useWalletStatus();
  const [target, setTarget] = useState<{ id: string; name: string } | null>(null);
  const [dialog, setDialog] = useState<WalletDialog | null>(null);
  const lock = useLockWallet();
  const list = wallets.data?.wallets ?? [];
  const activeId = wallets.data?.activeWalletId;
  const active = list.find((w) => w.id === activeId);
  const encrypted = status.data?.encrypted === true;
  const unlocked = status.data?.state === WalletState.UNLOCKED;
  const items: WalletItem[] = list.map((w) => ({
    label: w.name || w.id,
    checked: w.id === activeId,
    onSelect: () => {
      if (w.id !== activeId) {
        setTarget({ id: w.id, name: w.name || w.id });
      }
    },
  }));
  if (unlocked) {
    const actions: [WalletAction, WalletItem][] = [
      ['create', { label: 'Create new wallet', onSelect: () => router.push(createWalletPath) }],
      ['generate', { label: 'Generate wallet', onSelect: () => router.push(generateWalletPath) }],
      ['pasteSeed', { label: 'Paste seed phrase', onSelect: () => router.push(pasteSeedPath) }],
      ['importDescriptor', { label: 'Import descriptor', onSelect: () => setDialog('import') }],
    ];
    items.push(...actions.filter(([action]) => walletActionInMode(action)).map(([, item]) => item));
  }
  const encryption = walletActionInMode('encryption');
  if (encryption && unlocked && encrypted) {
    items.push(
      { label: 'Lock Wallet', onSelect: () => void lock() },
      { label: 'Change Password', onSelect: () => setDialog('change') },
      { label: 'Remove Encryption', onSelect: () => setDialog('remove') },
    );
  }
  if (encryption && unlocked && !encrypted) {
    items.push({ label: 'Encrypt Wallet', onSelect: () => setDialog('encrypt') });
  }
  const close = () => setDialog(null);
  const dialogs = (
    <>
      {target && (
        <SwitchWalletDialog from={active ? active.name || active.id : ''} to={target} onClose={() => setTarget(null)} />
      )}
      {(dialog === 'encrypt' || dialog === 'change') && (
        <PanelLayer>
          {dialog === 'encrypt' ? <EncryptWalletPanel onClose={close} /> : <ChangePasswordPanel onClose={close} />}
        </PanelLayer>
      )}
      {(dialog === 'remove' || dialog === 'import') && (
        <StepLayer>
          {dialog === 'remove' ? <RemoveEncryptionStep onClose={close} /> : <ImportDescriptorStep onClose={close} />}
        </StepLayer>
      )}
    </>
  );
  const newWallet = walletActionInMode('create') ? createWalletPath : generateWalletPath;
  return {
    name: wallets.data ? (active ? active.name || active.id : 'No wallet') : '…',
    avatar: (size) => (active ? <WalletAvatar wallet={active} size={size} /> : null),
    items,
    sheet: {
      wallets: list,
      activeWalletId: activeId ?? '',
      onSwitch: (w) => setTarget({ id: w.id, name: w.name || w.id }),
      onNew: unlocked ? () => router.push(newWallet) : null,
    },
    dialogs,
  };
}
