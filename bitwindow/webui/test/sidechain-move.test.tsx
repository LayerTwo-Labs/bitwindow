import { create } from '@bufbuild/protobuf';
import { createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { type ReactNode, useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { MovePanel } from '@/components/sidechain-move';
import { DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { BinaryStatusMsgSchema, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { depositFeeSats } from '@/lib/deposit';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';
import { formatDepositAddress } from '@/lib/sidechains';
import { storeUnit, unitKey } from '@/lib/unit';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/sidechains',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(() => {
  cleanup();
  window.localStorage.removeItem(unitKey);
});

type Calls = { deposits: unknown[]; withdrawals: unknown[] };

function renderMove({ withdraw, running = true }: { withdraw: boolean; running?: boolean }) {
  const calls: Calls = { deposits: [], withdrawals: [] };
  const drivechaind = createRouterTransport(({ service }) => {
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    service(BitcoinConfService, {
      listNetworks: () => ({ networks: [{ id: 'regtest', network: 'regtest', isCurrent: true, explorerHost: 'explorer.test' }] }),
    });
    service(WalletManagerService, {
      getWalletStatus: () => ({ state: WalletState.UNLOCKED, activeWalletId: 'w1' }),
      listWallets: () => ({ activeWalletId: 'w1', wallets: [{ id: 'w1', name: 'Main' }] }),
      estimateFee: () => ({ satPerVbyte: 2 }),
      getNewAddress: () => ({ address: 'bcrt1qown' }),
      createDeposit: (req) => {
        calls.deposits.push({ slot: req.slot, destination: req.destination, amountSats: req.amountSats, feeSats: req.feeSats });
        return { txid: 'a'.repeat(64) };
      },
    });
    service(ThunderService, {
      getNewAddress: () => ({ address: 'thunderaddr' }),
      getBalance: () => ({ availableSats: 50_000_000n, totalSats: 50_000_000n }),
      withdraw: (req) => {
        calls.withdrawals.push({ address: req.address, amountSats: req.amountSats, side: req.sideFeeSats, main: req.mainFeeSats });
        return { txid: 'b'.repeat(64) };
      },
    });
  });
  const bitwindowd = createRouterTransport(({ service }) => {
    service(DrivechainService, { listSidechains: () => ({ sidechains: [{ slot: 9, title: 'Thunder' }] }) });
  });
  function Seed({ children }: { children: ReactNode }) {
    const queryClient = useQueryClient();
    useState(() => {
      queryClient.setQueryData(keys.binaries, [
        create(BinaryStatusMsgSchema, { name: 'thunder', chainLayer: 2, slot: 9, connected: running, downloaded: true }),
      ]);
      queryClient.setQueryData(keys.balance, { balance: { confirmedSats: 100_000_000, pendingSats: 0 } });
    });
    return children;
  }
  render(
    <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
      <Seed>
        <MovePanel slot={9} withdraw={withdraw} onClose={() => {}} />
      </Seed>
    </RpcProvider>,
  );
  return calls;
}

describe('MovePanel', () => {
  it('deposits to Thunder from the wallet at the estimated fee', async () => {
    const calls = renderMove({ withdraw: false });
    const address = formatDepositAddress('thunderaddr', 9);
    expect(await screen.findByText('Your deposit is credited to Thunder after 2 blocks.')).toBeTruthy();
    expect(await screen.findByRole('button', { name: /To Address/ })).toBeTruthy();
    await screen.findByRole('button', { name: 'Edit Mainchain Fee' });
    fireEvent.change(screen.getByLabelText('Amount'), { target: { value: '0.01' } });
    const move = screen.getByRole('button', { name: 'Move' }) as HTMLButtonElement;
    await waitFor(() => expect(move.disabled).toBe(false));
    fireEvent.click(move);
    expect(await screen.findByText('0.0100,0000 ECX is on the way to Thunder')).toBeTruthy();
    expect(screen.getByText('After about 2 blocks')).toBeTruthy();
    expect(calls.deposits).toEqual([{ slot: 9, destination: address, amountSats: 1_000_000n, feeSats: depositFeeSats(2) }]);
    const open = vi.spyOn(window, 'open').mockReturnValue(null);
    fireEvent.click(await screen.findByRole('button', { name: /TXID/ }));
    expect(open).toHaveBeenCalledWith(`https://explorer.test/tx/${'a'.repeat(64)}`, '_blank', 'noopener,noreferrer');
    open.mockRestore();
  });

  it('takes the amount in szats and keeps the mainchain fee in the coin', async () => {
    storeUnit('subunit');
    const calls = renderMove({ withdraw: false });
    const fee = await screen.findByRole('button', { name: 'Edit Mainchain Fee' });
    await waitFor(() => expect(fee.textContent).toMatch(/\d\.\d{4},\d{4} ECX/));
    fireEvent.change(screen.getByLabelText('Amount'), { target: { value: '1000000' } });
    const move = screen.getByRole('button', { name: 'Move' }) as HTMLButtonElement;
    await waitFor(() => expect(move.disabled).toBe(false));
    fireEvent.click(move);
    expect(await screen.findByText('1 000 000 szats is on the way to Thunder')).toBeTruthy();
    expect(calls.deposits).toMatchObject([{ amountSats: 1_000_000n }]);
  });

  it('withdraws from Thunder to an address of the wallet with both fees', async () => {
    const calls = renderMove({ withdraw: true });
    expect(await screen.findByText('You cannot cancel a slow withdrawal.')).toBeTruthy();
    expect(screen.getByRole('button', { name: /Fast/ }).hasAttribute('disabled')).toBe(true);
    expect(await screen.findByRole('button', { name: /To Address/ })).toBeTruthy();
    fireEvent.change(screen.getByLabelText('Amount'), { target: { value: '0.002' } });
    const move = screen.getByRole('button', { name: 'Move' }) as HTMLButtonElement;
    await waitFor(() => expect(move.disabled).toBe(false));
    fireEvent.click(move);
    expect(await screen.findByText('0.0020,0000 ECX is on the way to eCash')).toBeTruthy();
    expect(screen.getByText('In 60 to 100 minutes')).toBeTruthy();
    expect(calls.withdrawals).toEqual([{ address: 'bcrt1qown', amountSats: 200_000n, side: 1_000n, main: 10_000n }]);
  });

  it('tells that a stopped chain must run before a withdrawal', async () => {
    renderMove({ withdraw: true, running: false });
    expect(await screen.findByText('Thunder must run before you can move coins out of it.')).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Move' }) as HTMLButtonElement).disabled).toBe(true);
  });

  it('turns the direction', async () => {
    renderMove({ withdraw: true });
    await screen.findByText('You cannot cancel a slow withdrawal.');
    fireEvent.click(screen.getByRole('button', { name: 'Change Direction' }));
    expect(await screen.findByText('Your deposit is credited to Thunder after 2 blocks.')).toBeTruthy();
    expect(screen.getByText('Fee Target')).toBeTruthy();
  });
});
