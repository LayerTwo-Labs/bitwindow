import { create } from '@bufbuild/protobuf';
import { createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { type ReactNode, useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { SendPanel } from '@/components/send';
import { ListSidechainsResponse_SidechainSchema } from '@/gen/drivechain/v1/drivechain_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { CoinSelectionStrategy, WalletService } from '@/gen/wallet/v1/wallet_pb';
import {
  type PreviewSendRequest,
  type SendTransactionRequest,
  WalletManagerService,
  WalletState,
} from '@/gen/walletmanager/v1/walletmanager_pb';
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

type Calls = { previews: PreviewSendRequest[]; sends: SendTransactionRequest[] };

function renderSend(calls: Calls = { previews: [], sends: [] }) {
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      getWalletStatus: () => ({ state: WalletState.UNLOCKED, activeWalletId: 'w1' }),
      getBalance: () => ({ confirmedSats: 90_000_000, unconfirmedSats: 0 }),
      listUnspent: () => ({ utxos: [] }),
      listFrozenCoins: () => ({ frozen: [], drafts: [] }),
      estimateFee: () => ({ satPerVbyte: 2 }),
      previewSend: (req) => {
        calls.previews.push(req);
        return { feeSats: 300n };
      },
      sendTransaction: (req) => {
        calls.sends.push(req);
        return { txid: 'f'.repeat(64) };
      },
    });
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    service(BitcoinConfService, {
      listNetworks: () => ({ networks: [{ id: 'regtest', network: 'regtest', isCurrent: true }] }),
    });
  });
  const bitwindowd = createRouterTransport(({ service }) => {
    service(WalletService, { getCoinSelectionStrategy: () => ({ strategy: CoinSelectionStrategy.UNSPECIFIED }) });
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
    <RpcProvider transport={transport} bitwindowdTransport={bitwindowd}>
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

  it('keeps a plain address in Send', () => {
    renderSend();
    paste('bcrt1qpay');
    expect(screen.getByRole('region', { name: 'Send' })).toBeTruthy();
    expect(screen.queryByTestId('peg')).toBeNull();
  });
});

describe('SendPanel with a deposit among two recipients', () => {
  const addRecipient = (address: string, value: string) => {
    fireEvent.click(within(send()).getByRole('button', { name: 'Add Recipient' }));
    const recipient = screen.getByRole('region', { name: 'Recipient' });
    fireEvent.change(within(recipient).getByLabelText('Amount'), { target: { value } });
    fireEvent.change(within(recipient).getByLabelText('To'), { target: { value: address } });
    return recipient;
  };
  const mainButton = () => within(send()).getByRole('button', { name: 'Send' }) as HTMLButtonElement;

  it('pays the address and the deposit in one transaction', async () => {
    const calls: Calls = { previews: [], sends: [] };
    renderSend(calls);
    fireEvent.change(within(send()).getByLabelText('Amount'), { target: { value: '0.1' } });
    paste('bcrt1qpay');
    const recipient = addRecipient(solana, '0.2');
    fireEvent.click(within(recipient).getByRole('button', { name: 'Done' }));
    expect(screen.queryByTestId('peg')).toBeNull();
    await waitFor(() =>
      expect(calls.previews.at(-1)).toMatchObject({
        destinations: { bcrt1qpay: 10_000_000n },
        deposits: [{ slot: 8, destination: solana, amountSats: 20_000_000n }],
      }),
    );
    await waitFor(() => expect(mainButton().disabled).toBe(false));
    fireEvent.click(mainButton());
    await waitFor(() => expect(calls.sends).toHaveLength(1));
    expect(calls.sends[0]).toMatchObject({
      destinations: { bcrt1qpay: 10_000_000n },
      deposits: [{ slot: 8, destination: solana, amountSats: 20_000_000n }],
    });
  });

  it('refuses a deposit that the sidechain fee leaves as dust', async () => {
    const calls: Calls = { previews: [], sends: [] };
    renderSend(calls);
    fireEvent.change(within(send()).getByLabelText('Amount'), { target: { value: '0.1' } });
    paste('bcrt1qpay');
    const recipient = addRecipient(solana, '0.00001');
    fireEvent.click(within(recipient).getByRole('button', { name: 'Done' }));
    expect(
      within(send()).getByText('Deposit must be more than 0.00001 ECX, and not dust after that sidechain fee'),
    ).toBeTruthy();
    await new Promise((resolve) => setTimeout(resolve, 50));
    expect(calls.previews.some((p) => p.deposits.length > 0)).toBe(false);
  });

  it('sets Max on a deposit row with the fee on top', async () => {
    const calls: Calls = { previews: [], sends: [] };
    renderSend(calls);
    fireEvent.change(within(send()).getByLabelText('Amount'), { target: { value: '0.1' } });
    paste('bcrt1qpay');
    const recipient = addRecipient(solana, '0.2');
    await waitFor(() => {
      fireEvent.click(within(recipient).getByRole('button', { name: 'Max' }));
      expect((within(recipient).getByLabelText('Amount') as HTMLInputElement).value).toBe('0.799997');
    });
    fireEvent.click(within(recipient).getByRole('button', { name: 'Done' }));
    await waitFor(() => expect(mainButton().disabled).toBe(false));
    fireEvent.click(mainButton());
    await waitFor(() => expect(calls.sends).toHaveLength(1));
    expect(calls.sends[0]).toMatchObject({
      destinations: { bcrt1qpay: 10_000_000n },
      deposits: [{ slot: 8, amountSats: 79_999_700n }],
      subtractFeeFromAddress: '',
    });
  });

  it('keeps the error for a bad checksum and sends nothing', async () => {
    const calls: Calls = { previews: [], sends: [] };
    renderSend(calls);
    fireEvent.change(within(send()).getByLabelText('Amount'), { target: { value: '0.1' } });
    paste('bcrt1qpay');
    const recipient = addRecipient(`${solana.slice(0, -6)}000000`, '0.2');
    expect(within(recipient).getByText('Invalid sidechain deposit address')).toBeTruthy();
    expect(calls.previews.every((p) => p.deposits.length === 0 && Object.keys(p.destinations).length === 1)).toBe(true);
  });
});
