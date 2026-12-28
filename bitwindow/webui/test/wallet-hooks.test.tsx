import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, renderHook, waitFor } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { depositFeeSats } from '@/lib/deposit';
import { RpcProvider } from '@/lib/rpc';
import {
  useDepositPreview,
  useDepositToSidechain,
  useWallet,
  useWalletSend,
  useWithdrawFromSidechain,
} from '@/lib/wallet-hooks';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/sidechains',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

type Calls = { deposits: unknown[]; withdrawals: unknown[]; transfers: unknown[] };

function setup() {
  const calls: Calls = { deposits: [], withdrawals: [], transfers: [] };
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      getWalletStatus: () => ({ state: WalletState.UNLOCKED, activeWalletId: 'w1' }),
      estimateFee: () => ({ satPerVbyte: 3 }),
      createDeposit: (req) => {
        calls.deposits.push({ slot: req.slot, destination: req.destination, amountSats: req.amountSats, feeSats: req.feeSats });
        return { txid: 'l1tx' };
      },
    });
    service(ThunderService, {
      withdraw: (req) => {
        calls.withdrawals.push({ address: req.address, amountSats: req.amountSats, sideFeeSats: req.sideFeeSats, mainFeeSats: req.mainFeeSats });
        return { txid: 'sidetx' };
      },
      transfer: (req) => {
        calls.transfers.push({ address: req.address, amountSats: req.amountSats });
        return { txid: 'sendtx' };
      },
    });
  });
  const wrapper = ({ children }: { children: ReactNode }) => (
    <RpcProvider transport={transport} bitwindowdTransport={transport}>
      {children}
    </RpcProvider>
  );
  return { calls, wrapper };
}

/** Renders hook once the wallet is connected. */
async function connected<T>(hook: () => T, wrapper: (p: { children: ReactNode }) => ReactNode) {
  const view = renderHook(() => ({ wallet: useWallet().wallet, hook: hook() }), { wrapper });
  await waitFor(() => expect(view.result.current.wallet).toBeDefined());
  return () => view.result.current.hook;
}

describe('wallet move hooks', () => {
  it('prices a deposit at the fee rate', async () => {
    const { wrapper } = setup();
    const { result } = renderHook(() => useDepositPreview(9, 's9_a_b', 50_000n, 2), { wrapper });
    await waitFor(() => expect(result.current.data).toBeDefined());
    expect(result.current.data).toEqual({ feeSats: depositFeeSats(2), totalSats: 50_000n + depositFeeSats(2), changeSats: 0n });
  });

  it('reads no preview without an amount', () => {
    const { wrapper } = setup();
    const { result } = renderHook(() => useDepositPreview(9, 's9_a_b', null), { wrapper });
    expect(result.current.fetchStatus).toBe('idle');
  });

  it('sends a deposit from the wallet', async () => {
    const { calls, wrapper } = setup();
    const deposit = await connected(useDepositToSidechain, wrapper);
    const txid = await deposit().mutateAsync({ slot: 9, address: 's9_a_b', amountSats: 10_000n });
    expect(txid).toBe('l1tx');
    expect(calls.deposits[0]).toEqual({ slot: 9, destination: 's9_a_b', amountSats: 10_000n, feeSats: depositFeeSats(3) });
  });

  it('withdraws from Thunder with both fees', async () => {
    const { calls, wrapper } = setup();
    const withdraw = await connected(useWithdrawFromSidechain, wrapper);
    const txid = await withdraw().mutateAsync({
      chain: 'thunder',
      l1Address: 'bc1x',
      amountSats: 20_000n,
      feeSats: 1_000n,
      mainchainFeeSats: 10_000n,
    });
    expect(txid).toBe('sidetx');
    expect(calls.withdrawals[0]).toEqual({ address: 'bc1x', amountSats: 20_000n, sideFeeSats: 1_000n, mainFeeSats: 10_000n });
  });

  it('sends Thunder coins', async () => {
    const { calls, wrapper } = setup();
    const send = await connected(() => useWalletSend('thunder'), wrapper);
    const txid = await send().mutateAsync({ to: 'tx1', amountSats: 5_000n });
    expect(txid).toBe('sendtx');
    expect(calls.transfers[0]).toEqual({ address: 'tx1', amountSats: 5_000n });
  });

  it('gives the error of a failed send', async () => {
    const transport = createRouterTransport(({ service }) => {
      service(WalletManagerService, { getWalletStatus: () => ({ state: WalletState.UNLOCKED }) });
      service(ThunderService, {
        transfer: () => {
          throw new ConnectError('not enough funds', Code.FailedPrecondition);
        },
      });
    });
    const wrapper = ({ children }: { children: ReactNode }) => (
      <RpcProvider transport={transport} bitwindowdTransport={transport}>
        {children}
      </RpcProvider>
    );
    const send = await connected(() => useWalletSend('thunder'), wrapper);
    await expect(send().mutateAsync({ to: 'tx1', amountSats: 5_000n })).rejects.toThrow(/not enough funds/);
  });
});
