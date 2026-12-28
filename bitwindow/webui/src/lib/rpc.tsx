'use client';

import type { DescService } from '@bufbuild/protobuf';
import { createClient, type Client, type Transport } from '@connectrpc/connect';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { createContext, useCallback, useContext, useMemo, useState, type ReactNode } from 'react';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { logout } from '@/lib/session';
import { clearSession, readSession } from '@/lib/token';
import { createAppTransport, keepAlive } from '@/lib/transport';

type Transports = { drivechaind: Transport; bitwindowd: Transport };

const TransportContext = createContext<Transports | null>(null);
const SignOutContext = createContext<(() => Promise<void>) | null>(null);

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

export function RpcProvider({
  children,
  transport,
  bitwindowdTransport,
}: {
  children: ReactNode;
  transport?: Transport;
  bitwindowdTransport?: Transport;
}) {
  const router = useRouter();
  const [queryClient] = useState(
    () => new QueryClient({ defaultOptions: { queries: { retry: 1, refetchOnWindowFocus: false } } }),
  );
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
