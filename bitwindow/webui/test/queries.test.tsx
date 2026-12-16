import { create } from '@bufbuild/protobuf';
import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { GetSyncStatusResponseSchema, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { useNetwork, useSyncStream } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({ useRouter: () => ({ replace: vi.fn() }), usePathname: () => '/' }));

afterEach(cleanup);

function NetworkName() {
  useSyncStream();
  const network = useNetwork();
  return <div>{network.name || 'none'}</div>;
}

describe('useSyncStream', () => {
  it('reads the network again when the L1 height changes', async () => {
    const names = ['Regtest', 'eCash'];
    let reads = 0;
    let next: () => void = () => {};
    const transport = createRouterTransport(({ service }) => {
      service(OrchestratorService, {
        getDatadirNetwork() {
          const name = names[Math.min(reads, names.length - 1)];
          reads++;
          return { selectedId: name.toLowerCase(), selectedName: name };
        },
        async *watchSyncStatus() {
          yield { status: create(GetSyncStatusResponseSchema, { mainchain: { blocks: 10 } }) };
          await new Promise<void>((resolve) => {
            next = resolve;
          });
          yield { status: create(GetSyncStatusResponseSchema, { mainchain: { blocks: 0 } }) };
          await new Promise(() => {});
        },
      });
    });
    render(
      <RpcProvider transport={transport}>
        <NetworkName />
      </RpcProvider>,
    );
    expect(await screen.findByText('Regtest')).toBeTruthy();
    next();
    expect(await screen.findByText('eCash')).toBeTruthy();
  });
});
