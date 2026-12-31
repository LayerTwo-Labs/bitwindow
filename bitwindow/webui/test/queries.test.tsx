import { create } from '@bufbuild/protobuf';
import { createRouterTransport } from '@connectrpc/connect';
import { useQuery } from '@tanstack/react-query';
import { cleanup, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { GetSyncStatusResponseSchema, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { keys, useBalanceStream, useFrozenCoins, useNetwork, useSyncStream, useUtxos } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ replace: vi.fn() }), usePathname: () => '/' }));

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

describe('useBalanceStream', () => {
  it('reads a send preview again on a new transaction, not on a wallet write alone', async () => {
    const frames = [
      { walletId: 'w', newestTxid: 'a', walletWrites: 1n },
      { walletId: 'w', newestTxid: 'a', walletWrites: 2n },
      { walletId: 'w', newestTxid: 'a', walletWrites: 3n },
      { walletId: 'w', newestTxid: 'b', walletWrites: 4n },
    ];
    const step: (() => void)[] = [];
    const reads = { preview: 0, utxos: 0 };
    const transport = createRouterTransport(({ service }) => {
      service(WalletManagerService, {
        async *watchBalance() {
          for (const frame of frames) {
            await new Promise<void>((resolve) => step.push(resolve));
            yield frame;
          }
        },
        listUnspent: () => {
          reads.utxos++;
          return {};
        },
      });
    });
    function Probe() {
      useBalanceStream();
      const preview = useQuery({
        queryKey: [...keys.l1, 'previewSend', 'x'],
        queryFn: () => {
          reads.preview++;
          return reads.preview;
        },
      });
      useUtxos();
      return <div>preview {preview.data ?? 0}</div>;
    }
    render(
      <RpcProvider transport={transport}>
        <Probe />
      </RpcProvider>,
    );
    await screen.findByText('preview 1');
    for (let i = 0; i < 3; i++) {
      await waitFor(() => expect(step.length).toBe(i + 1));
      step[i]();
    }
    await waitFor(() => expect(reads.utxos).toBe(3));
    expect(reads.preview).toBe(1);
    await waitFor(() => expect(step.length).toBe(4));
    step[3]();
    await screen.findByText('preview 2');
  });

  it('reads the frozen coins again when another client changes them', async () => {
    const frames = [
      { walletId: 'w', newestTxid: 'a', walletWrites: 1n, holdWrites: 1n },
      { walletId: 'w', newestTxid: 'a', walletWrites: 1n, holdWrites: 2n },
    ];
    const step: (() => void)[] = [];
    let reads = 0;
    const transport = createRouterTransport(({ service }) => {
      service(WalletManagerService, {
        async *watchBalance() {
          for (const frame of frames) {
            await new Promise<void>((resolve) => step.push(resolve));
            yield frame;
          }
        },
        listFrozenCoins: () => {
          reads++;
          return {};
        },
      });
    });
    function Probe() {
      useBalanceStream();
      useFrozenCoins();
      return null;
    }
    render(
      <RpcProvider transport={transport}>
        <Probe />
      </RpcProvider>,
    );
    await waitFor(() => expect(reads).toBe(1));
    await waitFor(() => expect(step.length).toBe(1));
    step[0]();
    await waitFor(() => expect(step.length).toBe(2));
    expect(reads).toBe(1);
    step[1]();
    await waitFor(() => expect(reads).toBe(2));
  });
});
