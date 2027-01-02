import { create } from '@bufbuild/protobuf';
import { createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { type ReactNode, useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { SendPanel } from '@/components/send';
import { ListSidechainsResponse_SidechainSchema } from '@/gen/drivechain/v1/drivechain_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';
import { formatDepositAddress } from '@/lib/sidechains';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/send',
  useSearchParams: () => new URLSearchParams(),
}));

type PegProps = { slot: number | null; withdraw: boolean; to?: string; amount?: string };

vi.mock('@/components/sidechain-move', () => ({
  MovePanel: ({ slot, withdraw, to, amount }: PegProps) => (
    <div data-testid="peg">{JSON.stringify({ slot, withdraw, to, amount })}</div>
  ),
}));

afterEach(cleanup);

function renderSend() {
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      getWalletStatus: () => ({ state: WalletState.UNLOCKED, activeWalletId: 'w1' }),
      getBalance: () => ({ confirmedSats: 90_000_000, unconfirmedSats: 0 }),
      listUnspent: () => ({ utxos: [] }),
      listFrozenCoins: () => ({ frozen: [], drafts: [] }),
      estimateFee: () => ({ satPerVbyte: 2 }),
      previewSend: () => ({ feeSats: 300n }),
    });
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    service(BitcoinConfService, {
      listNetworks: () => ({ networks: [{ id: 'regtest', network: 'regtest', isCurrent: true }] }),
    });
  });
  function Seed({ children }: { children: ReactNode }) {
    const queryClient = useQueryClient();
    useState(() =>
      queryClient.setQueryData(
        keys.slots,
        new Map([8, 9].map((slot) => [slot, create(ListSidechainsResponse_SidechainSchema, { slot })])),
      ),
    );
    return children;
  }
  render(
    <RpcProvider transport={transport} bitwindowdTransport={createRouterTransport(() => {})}>
      <Seed>
        <SendPanel onClose={() => {}} />
      </Seed>
    </RpcProvider>,
  );
}

const send = () => screen.getByRole('region', { name: 'Send' });
const paste = (text: string) => fireEvent.change(within(send()).getByLabelText('To'), { target: { value: text } });
const solana = formatDepositAddress('761L46akhineBWGokj3doocAnvZjPAzViXSn2xYN398N', 8);

describe('SendPanel with a deposit address', () => {
  it('opens Peg to the slot with the address and the amount', () => {
    renderSend();
    fireEvent.change(within(send()).getByLabelText('Amount'), { target: { value: '0.1' } });
    paste(solana);
    expect(JSON.parse(screen.getByTestId('peg').textContent ?? '')).toEqual({
      slot: 8,
      withdraw: false,
      to: solana,
      amount: '0.1',
    });
  });

  it('shows the error for a bad checksum', () => {
    renderSend();
    paste(`${solana.slice(0, -6)}000000`);
    expect(within(send()).getByText('Invalid sidechain deposit address')).toBeTruthy();
    expect(screen.queryByTestId('peg')).toBeNull();
  });

  it('shows the error for a slot that the network does not have', () => {
    renderSend();
    paste(formatDepositAddress('761L46akhineBWGokj3doocAnvZjPAzViXSn2xYN398N', 7));
    expect(within(send()).getByText('Invalid sidechain deposit address')).toBeTruthy();
    expect(screen.queryByTestId('peg')).toBeNull();
  });

  it('shows the error for a deposit address among more recipients', () => {
    renderSend();
    paste('bcrt1qpay');
    fireEvent.click(within(send()).getByRole('button', { name: 'Add Recipient' }));
    const recipient = screen.getByRole('region', { name: 'Recipient' });
    fireEvent.change(within(recipient).getByLabelText('To'), { target: { value: solana } });
    expect(within(recipient).getByText('Send a sidechain deposit to one address only.')).toBeTruthy();
    expect(screen.queryByTestId('peg')).toBeNull();
  });

  it('keeps a plain address in Send', () => {
    renderSend();
    paste('bcrt1qpay');
    expect(screen.getByRole('region', { name: 'Send' })).toBeTruthy();
    expect(screen.queryByTestId('peg')).toBeNull();
  });
});
