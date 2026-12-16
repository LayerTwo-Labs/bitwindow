'use client';

import type { DescService } from '@bufbuild/protobuf';
import { createClient, type Client, type Transport } from '@connectrpc/connect';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { createContext, useContext, useMemo, useState, type ReactNode } from 'react';
import { clearToken, readToken } from '@/lib/token';
import { createAppTransport } from '@/lib/transport';

const TransportContext = createContext<Transport | null>(null);

export function RpcProvider({ children, transport: given }: { children: ReactNode; transport?: Transport }) {
  const router = useRouter();
  const [queryClient] = useState(
    () => new QueryClient({ defaultOptions: { queries: { retry: 1, refetchOnWindowFocus: false } } }),
  );
  const [transport] = useState(
    () =>
      given ??
      createAppTransport(readToken, () => {
        clearToken();
        queryClient.clear();
        router.replace('/login');
      }),
  );
  return (
    <TransportContext.Provider value={transport}>
      <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>
    </TransportContext.Provider>
  );
}

export function useClient<T extends DescService>(service: T): Client<T> {
  const transport = useContext(TransportContext);
  if (!transport) {
    throw new Error('useClient needs an RpcProvider');
  }
  return useMemo(() => createClient(service, transport), [service, transport]);
}
