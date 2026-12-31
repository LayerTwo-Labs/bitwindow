import { create } from '@bufbuild/protobuf';
import { createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { act, cleanup, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { TransactionEntrySchema, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';
import type { ChainId } from '@/lib/wallet';
import { useWalletBalance, useWalletTransactions } from '@/lib/wallet-hooks';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

let client: ReturnType<typeof useQueryClient> | null = null;

function Probe({ chain }: { chain: ChainId }) {
  client = useQueryClient();
  const balance = useWalletBalance(chain);
  const txs = useWalletTransactions(chain);
  return (
    <>
      <div data-testid="balance">
        {balance.data ? `${balance.data.confirmedSats}/${balance.data.pendingSats}` : (balance.error?.message ?? '')}
      </div>
      <div data-testid="txs">{txs.data?.map((tx) => `${tx.txid}:${tx.amountSats}:${tx.feeSats}:${tx.time}`).join(',')}</div>
    </>
  );
}

function setup(chain: ChainId) {
  const calls: string[] = [];
  let thunderSats = 600n;
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      getWalletStatus: () => {
        calls.push('status');
        return { activeWalletId: 'w' };
      },
      getBalance: () => ({ confirmedSats: 120_000, unconfirmedSats: -500 }),
      listTransactions: () => ({
        transactions: [
          create(TransactionEntrySchema, { txid: 'a', category: 'receive', amountSats: 7_000n, time: 200n }),
          create(TransactionEntrySchema, { txid: 'b', category: 'send', amountSats: -3_000n, fee: -0.00000141, time: 100n }),
        ],
      }),
    });
    service(ThunderService, {
      getBalance: () => {
        const res = { totalSats: thunderSats + 300n, availableSats: thunderSats };
        thunderSats += 100n;
        return res;
      },
      listWalletTransactions: () => ({ transactions: [{ txid: 't', valueSats: 50n, feeSats: 1n, blockHeight: 3, blockTime: 40n }] }),
    });
  });
  render(
    <RpcProvider transport={transport} bitwindowdTransport={transport}>
      <Probe chain={chain} />
    </RpcProvider>,
  );
  return calls;
}

describe('wallet hooks', () => {
  it('reads the L1 balance and transactions through the wallet', async () => {
    const calls = setup('l1');
    await waitFor(() => expect(screen.getByTestId('balance').textContent).toBe('120000/-500'));
    await waitFor(() => expect(screen.getByTestId('txs').textContent).toBe('a:7000:0:200,b:-3141:141:100'));
    expect(calls).toEqual(['status']);
  });

  it('reads the Thunder balance and transactions through the wallet', async () => {
    setup('thunder');
    await waitFor(() => expect(screen.getByTestId('balance').textContent).toBe('600/300'));
    await waitFor(() => expect(screen.getByTestId('txs').textContent).toBe('t:50:1:40'));
  });

  it('reads the Thunder balance again when the sync stream refreshes Thunder', async () => {
    setup('thunder');
    await waitFor(() => expect(screen.getByTestId('balance').textContent).toBe('600/300'));
    await act(() => client?.invalidateQueries({ queryKey: keys.chain('thunder') }));
    await waitFor(() => expect(screen.getByTestId('balance').textContent).toBe('700/300'));
  });
});
