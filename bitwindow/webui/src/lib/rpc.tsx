'use client';

import type { DescService } from '@bufbuild/protobuf';
import { type Client, Code, ConnectError, createClient, type Transport } from '@connectrpc/connect';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { createContext, type ReactNode, useCallback, useContext, useEffect, useMemo, useState, useSyncExternalStore } from 'react';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { gatewayUrl, publicMode, sidechainShown } from '@/lib/mode';
import { useRouter } from '@/lib/navigation';
import { notifications } from '@/lib/notifications';
import { keys } from '@/lib/queries';
import { logout } from '@/lib/session';
import { clearSession, readSession } from '@/lib/token';
import { createAppTransport, keepAlive } from '@/lib/transport';
import { publicReadClient, webTransport } from '@/lib/wallet';
import { browserNodeProcedures, browserNodeTransport } from '@/lib/wallet/browser-node';
import { watchAutoReveal } from '@/lib/wallet/browser-truthcoin';
import { PublicSession } from '@/lib/wallet/public-session';
import { publicNodeTransport } from '@/lib/wallet/public-transport';

type Transports = { drivechaind: Transport; bitwindowd: Transport };

const TransportContext = createContext<Transports | null>(null);
const SignOutContext = createContext<(() => Promise<void>) | null>(null);
const PublicSessionContext = createContext<PublicSession | null>(null);

/** The session and the node transports of public mode. The browser wallet answers the wallet calls. */
function buildPublic(): { session: PublicSession; transports: Transports } {
  const server = webTransport(gatewayUrl);
  const session = new PublicSession({
    vault: { transport: server },
    read: publicReadClient(server),
    storage: {
      getItem: (key) => window.localStorage.getItem(key),
      setItem: (key, value) => window.localStorage.setItem(key, value),
      removeItem: (key) => window.localStorage.removeItem(key),
    },
  });
  if (sidechainShown('truthcoin')) {
    watchAutoReveal(session, {
      revealed: () => notifications.add({ title: 'Ballot revealed automatically', content: '', kind: 'success' }),
      failed: (err) => notifications.add({ title: err.message, content: '', kind: 'error' }),
    });
  }
  const node = publicNodeTransport({
    wallet: browserNodeTransport(session),
    local: browserNodeProcedures,
    server,
  });
  return { session, transports: { drivechaind: node, bitwindowd: node } };
}

function buildTransports(onUnauthenticated: () => void): Transports {
  const touched = keepAlive(async (listener) => {
    if (listener === 'drivechaind') {
      await createClient(WalletManagerService, transports.drivechaind).getWalletStatus({});
    } else {
      await createClient(BitwindowdService, transports.bitwindowd).getSyncInfo({});
    }
  });
  const transports: Transports = {
    drivechaind: createAppTransport(
      () => '',
      () => readSession()?.drivechaind ?? null,
      onUnauthenticated,
      () => touched('drivechaind'),
    ),
    bitwindowd: createAppTransport(
      () => readSession()?.bitwindowdUrl ?? '',
      () => readSession()?.bitwindowd ?? null,
      onUnauthenticated,
      () => touched('bitwindowd'),
    ),
  };
  return transports;
}

export function RpcProvider(props: { children: ReactNode; transport?: Transport; bitwindowdTransport?: Transport }) {
  return publicMode ? <PublicRpcProvider>{props.children}</PublicRpcProvider> : <NodeRpcProvider {...props} />;
}

const finalCodes: ReadonlySet<Code> = new Set([
  Code.Unimplemented,
  Code.InvalidArgument,
  Code.NotFound,
  Code.PermissionDenied,
  Code.Unauthenticated,
  Code.FailedPrecondition,
  // A second try adds to the calls over the limit.
  Code.ResourceExhausted,
]);

/** Whether a query tries a failed read again: one time, and never when the answer cannot change. */
export function retryRead(failures: number, err: unknown): boolean {
  return failures < 1 && !(err instanceof ConnectError && finalCodes.has(err.code));
}

function newQueryClient() {
  return new QueryClient({ defaultOptions: { queries: { retry: retryRead, refetchOnWindowFocus: false } } });
}

/** Refreshes the reads at each session change, and the Thunder and BitNames reads at each wallet change. */
export function refreshOnSession(session: PublicSession, queryClient: QueryClient): () => void {
  const unsubscribe = session.subscribe(() => void queryClient.invalidateQueries());
  // The node sync stream has no Thunder tip in public mode.
  const unwatch = session.subscribeWallet((err) => {
    if (!err) {
      void queryClient.invalidateQueries({ queryKey: keys.chain('thunder') });
      void queryClient.invalidateQueries({ queryKey: keys.chain('bitnames') });
      void queryClient.invalidateQueries({ queryKey: keys.chain('truthcoin') });
    }
  });
  return () => {
    unsubscribe();
    unwatch();
  };
}

function PublicRpcProvider({ children }: { children: ReactNode }) {
  const [queryClient] = useState(newQueryClient);
  const [built] = useState(buildPublic);
  useEffect(() => {
    const unsubscribe = refreshOnSession(built.session, queryClient);
    void built.session.start();
    return unsubscribe;
  }, [built, queryClient]);
  const signOut = useCallback(async () => {
    try {
      await built.session.signOut();
    } finally {
      queryClient.clear();
    }
  }, [built, queryClient]);
  return (
    <TransportContext.Provider value={built.transports}>
      <PublicSessionContext.Provider value={built.session}>
        <SignOutContext.Provider value={signOut}>
          <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>
        </SignOutContext.Provider>
      </PublicSessionContext.Provider>
    </TransportContext.Provider>
  );
}

/** The passkey session of public mode. Throws in node mode. */
function usePublicSignedIn(): boolean {
  const session = usePublicSession();
  return useSyncExternalStore(
    session.subscribe,
    () => ['open', 'noWallet'].includes(session.snapshot().status),
    () => false,
  );
}

/** True while the user can sign out: always in node mode, with an open vault in public mode. */
export const useSignedIn: () => boolean = publicMode ? usePublicSignedIn : () => true;

export function usePublicSession(): PublicSession {
  const session = useContext(PublicSessionContext);
  if (!session) {
    throw new Error('usePublicSession needs public mode');
  }
  return session;
}

function NodeRpcProvider({
  children,
  transport,
  bitwindowdTransport,
}: {
  children: ReactNode;
  transport?: Transport;
  bitwindowdTransport?: Transport;
}) {
  const router = useRouter();
  const [queryClient] = useState(newQueryClient);
  const signOut = useCallback(async () => {
    const session = readSession();
    try {
      if (session) {
        await logout(session);
      }
    } finally {
      clearSession();
      queryClient.clear();
      router.replace('/login');
    }
  }, [queryClient, router]);
  const [transports] = useState<Transports>(() => {
    const built = buildTransports(() => {
      void signOut().catch(() => {});
    });
    return { drivechaind: transport ?? built.drivechaind, bitwindowd: bitwindowdTransport ?? built.bitwindowd };
  });
  return (
    <TransportContext.Provider value={transports}>
      <SignOutContext.Provider value={signOut}>
        <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>
      </SignOutContext.Provider>
    </TransportContext.Provider>
  );
}

function useTransports(): Transports {
  const transports = useContext(TransportContext);
  if (!transports) {
    throw new Error('the RPC hooks need an RpcProvider');
  }
  return transports;
}

/** The transports of the two node listeners. */
export function useNodeTransports(): Transports {
  return useTransports();
}

/** The transport of the drivechaind listener. */
export function useDrivechaindTransport(): Transport {
  return useTransports().drivechaind;
}

/** A client for a drivechaind service. */
export function useClient<T extends DescService>(service: T): Client<T> {
  const { drivechaind } = useTransports();
  return useMemo(() => createClient(service, drivechaind), [service, drivechaind]);
}

/** A client for a bitwindowd service. */
export function useBitwindowdClient<T extends DescService>(service: T): Client<T> {
  const { bitwindowd } = useTransports();
  return useMemo(() => createClient(service, bitwindowd), [service, bitwindowd]);
}

/** Ends the web session on both listeners and goes to the sign-in page. */
export function useSignOut(): () => Promise<void> {
  const signOut = useContext(SignOutContext);
  if (!signOut) {
    throw new Error('useSignOut needs an RpcProvider');
  }
  return signOut;
}
