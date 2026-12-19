import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { type ReactNode, useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { DepositForm } from '@/components/sidechain-deposit';
import { walletPasswordHeader } from '@/components/wallet-password';
import { BitnamesService } from '@/gen/bitnames/v1/bitnames_pb';
import { BinaryStatusMsgSchema, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';
import { formatDepositAddress } from '@/lib/sidechains';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/sidechains',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

type Deposit = { walletId: string; slot: bigint; destination: string; amount: number; fee: number; password: string | null };

function Balance({ children }: { children: ReactNode }) {
  const queryClient = useQueryClient();
  useState(() => queryClient.setQueryData(keys.balance, { balance: { confirmedSats: 100_000_000, pendingSats: 0 } }));
  return children;
}

const twoWallets = [
  { id: 'w1', name: 'Main' },
  { id: 'w2', name: 'Savings' },
  { id: 'w3', name: 'Watch', watchOnly: true },
];

function renderDeposit({
  connected,
  addressCalls,
  wallets = [{ id: 'w1', name: 'Main' }],
}: {
  connected: boolean;
  addressCalls: (string | null)[];
  wallets?: { id: string; name: string; watchOnly?: boolean }[];
}) {
  const deposits: Deposit[] = [];
  const drivechaind = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      listWallets: () => ({ activeWalletId: 'w1', wallets }),
      estimateFee: () => ({ satPerVbyte: 2 }),
      getBalance: (req) => ({ confirmedSats: req.walletId === 'w2' ? 30_000_000 : 100_000_000 }),
    });
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    service(BitnamesService, {
      getNewAddress: (_req, ctx) => {
        addressCalls.push(ctx.requestHeader.get(walletPasswordHeader));
        return { address: 'names1' };
      },
    });
  });
  const bitwindowd = createRouterTransport(({ service }) => {
    service(WalletService, {
      listSidechainDeposits: () => ({ deposits: [] }),
      createSidechainDeposit: (req, ctx) => {
        const password = ctx.requestHeader.get(walletPasswordHeader);
        if (!password) {
          throw new ConnectError('enter the wallet password', Code.PermissionDenied);
        }
        deposits.push({ walletId: req.walletId, slot: req.slot, destination: req.destination, amount: req.amount, fee: req.fee, password });
        return { txid: 'f'.repeat(64) };
      },
    });
  });
  const binary = create(BinaryStatusMsgSchema, { name: 'bitnames', displayName: 'BitNames', chainLayer: 2, slot: 2, connected });
  render(
    <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
      <Balance>
        <DepositForm slot={2} name="BitNames" binary={binary} />
      </Balance>
    </RpcProvider>,
  );
  return deposits;
}

async function fill(amount: string) {
  fireEvent.change(screen.getByLabelText(/^Deposit Amount/), { target: { value: amount } });
  await waitFor(() => expect((screen.getByLabelText(/^Fee \(/) as HTMLInputElement).value).not.toBe(''));
  fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: 'pw' } });
  fireEvent.click(screen.getByRole('button', { name: 'Deposit' }));
}

describe('DepositForm', () => {
  it('gets a new address from a running node with the same password', async () => {
    const addressCalls: (string | null)[] = [];
    const deposits = renderDeposit({ connected: true, addressCalls });
    await fill('0.1');
    expect(await screen.findByText('f'.repeat(64))).toBeTruthy();
    expect(addressCalls).toEqual(['cHc=']);
    expect(deposits).toEqual([
      {
        walletId: 'w1',
        slot: 2n,
        destination: formatDepositAddress('names1', 2),
        amount: 0.1,
        fee: 0.00000748,
        password: 'cHc=',
      },
    ]);
  });

  it('asks for an address when the node does not run', async () => {
    const addressCalls: (string | null)[] = [];
    const deposits = renderDeposit({ connected: false, addressCalls });
    expect(await screen.findByText('BitNames is not running. Paste a deposit address.')).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Deposit' }) as HTMLButtonElement).disabled).toBe(true);

    fireEvent.change(screen.getByLabelText(/^An address you own/), { target: { value: formatDepositAddress('x', 9) } });
    await fill('0.1');
    expect(await screen.findByText('This address is for sidechain 9, not BitNames (slot 2)')).toBeTruthy();

    fireEvent.change(screen.getByLabelText(/^An address you own/), { target: { value: formatDepositAddress('x', 2) } });
    await fill('0.1');
    await waitFor(() => expect(deposits.map((d) => d.destination)).toEqual([formatDepositAddress('x', 2)]));
    expect(addressCalls).toEqual([]);
  });

  it('stops an amount over the balance', async () => {
    renderDeposit({ connected: true, addressCalls: [] });
    fireEvent.change(screen.getByLabelText(/^Deposit Amount/), { target: { value: '1' } });
    expect(await screen.findByText('The amount and the fee are more than the available balance')).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Deposit' }) as HTMLButtonElement).disabled).toBe(true);
  });

  it('funds the deposit from the picked wallet', async () => {
    const deposits = renderDeposit({ connected: true, addressCalls: [], wallets: twoWallets });
    const picker = await screen.findByRole('button', { name: 'From Wallet' });
    fireEvent.click(picker);
    const items = (await screen.findAllByRole('menuitem')).map((i) => i.textContent);
    expect(items).toEqual(['Main · 1.0000,0000 ECX', 'Savings · 0.3000,0000 ECX']);
    fireEvent.click(screen.getByRole('menuitem', { name: /^Savings/ }));
    await waitFor(() => expect(picker.textContent).toContain('Savings'));
    fireEvent.change(screen.getByLabelText(/^Deposit Amount/), { target: { value: '0.5' } });
    expect(await screen.findByText('The amount and the fee are more than the available balance')).toBeTruthy();
    await fill('0.1');
    await waitFor(() => expect(deposits.map((d) => d.walletId)).toEqual(['w2']));
  });
});

