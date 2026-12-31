import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { useGetCoins } from '@/components/faucet';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { type ClaimFaucetRequest, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { notifications } from '@/lib/notifications';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/wallet',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(() => {
  cleanup();
  act(() => {
    notifications.clearAll();
    for (const toast of notifications.snapshot().toasts) {
      notifications.closeToast(toast.id);
    }
  });
});

const txid = 'f'.repeat(64);

function Harness() {
  const coins = useGetCoins();
  return (
    <>
      {coins.shown && (
        <button type="button" disabled={coins.claiming} onClick={coins.claim}>
          {coins.claiming ? 'Claiming' : 'Get Coins'}
        </button>
      )}
    </>
  );
}

function setup(available: boolean, claim: (req: ClaimFaucetRequest) => Promise<{ txid: string }>) {
  const claims: ClaimFaucetRequest[] = [];
  const transport = createRouterTransport(({ service }) => {
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'signet', selectedName: 'Signet' }) });
    service(BitcoinConfService, {
      listNetworks: () => ({
        networks: [{ id: 'signet', network: 'signet', isCurrent: true, explorerHost: 'explorer.example' }],
      }),
    });
    service(WalletManagerService, {
      getFaucet: () => (available ? { available: true, amountBtc: 2.1 } : { available: false }),
      claimFaucet: (req) => {
        claims.push(req);
        return claim(req);
      },
    });
  });
  render(
    <RpcProvider transport={transport}>
      <Harness />
    </RpcProvider>,
  );
  return { claims };
}

describe('useGetCoins', () => {
  it('shows nothing when the network has no faucet', async () => {
    setup(false, async () => ({ txid }));
    await new Promise((r) => setTimeout(r, 50));
    expect(screen.queryByRole('button', { name: 'Get Coins' })).toBeNull();
  });

  it('claims the catalog amount and adds a notification with the explorer link', async () => {
    let finish: (v: { txid: string }) => void = () => {};
    const { claims } = setup(
      true,
      () =>
        new Promise((resolve) => {
          finish = resolve;
        }),
    );
    fireEvent.click(await screen.findByRole('button', { name: 'Get Coins' }));

    const busy = await screen.findByRole('button', { name: 'Claiming' });
    expect((busy as HTMLButtonElement).disabled).toBe(true);
    expect(claims).toHaveLength(1);
    expect(claims[0].amountBtc).toBe(2.1);
    expect(claims[0].destination).toBe('');

    await act(async () => finish({ txid }));
    await screen.findByRole('button', { name: 'Get Coins' });
    const [item] = notifications.snapshot().history;
    expect(item.title).toBe('2.1 ECX is on the way to your wallet');
    expect(item.content).toBe(txid);
    expect(item.kind).toBe('info');
    expect(item.links).toEqual([{ text: 'View transaction', url: `https://explorer.example/tx/${txid}` }]);
  });

  it('shows the server message in an error toast and keeps the button label', async () => {
    let fail = true;
    setup(true, async () => {
      if (fail) {
        throw new ConnectError('you can claim coins again in 12 min', Code.ResourceExhausted);
      }
      return { txid };
    });
    fireEvent.click(await screen.findByRole('button', { name: 'Get Coins' }));
    await waitFor(() => expect(notifications.snapshot().toasts).toHaveLength(1));
    expect(notifications.snapshot().toasts[0]).toMatchObject({
      title: 'Failed to claim from faucet: you can claim coins again in 12 min',
      kind: 'error',
    });
    expect(await screen.findByRole('button', { name: 'Get Coins' })).toBeTruthy();

    fail = false;
    fireEvent.click(screen.getByRole('button', { name: 'Get Coins' }));
    await waitFor(() => expect(notifications.snapshot().history).toHaveLength(2));
  });
});
