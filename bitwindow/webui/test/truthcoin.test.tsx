import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { MarketDetail } from '@/components/truthcoin-market';
import { MarketExplorer } from '@/components/truthcoin-markets';
import { Portfolio } from '@/components/truthcoin-portfolio';
import { SendVotecoinCard } from '@/components/truthcoin-voting';
import { encodeWalletPassword, walletPasswordHeader } from '@/components/wallet-password';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';
import { RpcProvider } from '@/lib/rpc';

const push = vi.fn();
vi.mock('next/navigation', () => ({
  useRouter: () => ({ push, replace: vi.fn() }),
  usePathname: () => '/chain',
  useSearchParams: () => new URLSearchParams('name=truthcoin'),
}));

afterEach(() => {
  cleanup();
  push.mockReset();
});

const market = {
  market_id: 'm1',
  title: 'Will it rain?',
  description: 'Rain at noon.',
  state: 'Trading',
  creator_address: 'tc1maker',
  trading_fee_rate: 0.005,
  tags: ['weather'],
  total_volume_sats: 12_000,
  dimensions: [{ decision_id: 'd1', name: 'Rain', kind: { type: 'binary' } }],
  outcomes: [
    { outcome_index: 0, name: 'Rain: No', price: 0.35, coordinates: [0] },
    { outcome_index: 1, name: 'Rain: Yes', price: 0.65, coordinates: [1] },
  ],
};

const goodPassword = encodeWalletPassword('kitpass');

type Calls = { buys: unknown[]; sells: unknown[]; votecoin: unknown[]; previews: number };

function renderWith(node: React.ReactNode) {
  const calls: Calls = { buys: [], sells: [], votecoin: [], previews: 0 };
  const guard = (header: string | null) => {
    if (header !== goodPassword) {
      throw new ConnectError('wrong wallet password', Code.PermissionDenied);
    }
  };
  const transport = createRouterTransport(({ service }) => {
    service(OrchestratorService, {
      getSidechainBalance: () => ({ confirmedSats: 1_000_000n }),
      getDatadirNetwork: () => ({ selectedId: 'regtest' }),
    });
    service(TruthcoinService, {
      marketList: () => ({
        marketsJson: JSON.stringify([{ market_id: 'm1', title: market.title, outcome_count: 2, state: 'Trading', volume_sats: 12_000 }]),
      }),
      marketGet: () => ({ marketJson: JSON.stringify(market) }),
      marketPriceHistory: () => ({ pointsJson: '[]' }),
      getWalletAddresses: () => ({ addresses: ['tc1a'] }),
      marketPositions: () => ({
        positionsJson: JSON.stringify({
          address: 'tc1a',
          total_value: 650,
          positions: [
            {
              market_id: 'm1',
              outcome_index: 1,
              outcome_name: 'Yes',
              shares: 1000,
              current_price: 0.65,
              current_value: 650,
              unrealized_pnl: 50,
              cost_basis: 600,
            },
          ],
        }),
      }),
      marketBuyPreview: (req, ctx) => {
        calls.previews++;
        expect(ctx.requestHeader.get(walletPasswordHeader)).toBeNull();
        return { resultJson: JSON.stringify({ cost_sats: Number(req.sharesAmount) * 0.66, trading_fee_sats: 10, new_price: 0.7 }) };
      },
      marketSellPreview: (_req, ctx) => {
        expect(ctx.requestHeader.get(walletPasswordHeader)).toBeNull();
        return { resultJson: JSON.stringify({ proceeds_sats: 300, trading_fee_sats: 2, net_proceeds_sats: 298, new_price: 0.6 }) };
      },
      marketBuy: (req, ctx) => {
        guard(ctx.requestHeader.get(walletPasswordHeader));
        calls.buys.push({ outcome: req.outcomeIndex, shares: req.sharesAmount, maxCost: req.maxCost });
        return { resultJson: JSON.stringify({ txid: 'b'.repeat(64) }) };
      },
      marketSell: (req, ctx) => {
        guard(ctx.requestHeader.get(walletPasswordHeader));
        calls.sells.push({ shares: req.sharesAmount, seller: req.sellerAddress, minProceeds: req.minProceeds });
        return { resultJson: JSON.stringify({ txid: 'c'.repeat(64) }) };
      },
      transferVotecoin: (req, ctx) => {
        guard(ctx.requestHeader.get(walletPasswordHeader));
        calls.votecoin.push({ dest: req.dest, units: req.votecoinUnits, sender: req.sender });
        return { txid: 'd'.repeat(64) };
      },
    });
  });
  render(<RpcProvider transport={transport}>{node}</RpcProvider>);
  return calls;
}

async function confirm(password: string) {
  const dialog = await screen.findByRole('dialog');
  fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: password } });
  fireEvent.click(within(dialog).getByRole('button', { name: /^Confirm/ }));
  return dialog;
}

describe('MarketExplorer', () => {
  it('shows the market card with its prices and opens a buy', async () => {
    renderWith(<MarketExplorer />);
    const card = await screen.findByRole('link', { name: 'Will it rain?' });
    fireEvent.click(await within(card).findByRole('button', { name: /Buy Yes/ }));
    expect(push).toHaveBeenCalledWith('/chain?name=truthcoin&tab=markets&market=m1&outcome=1');
  });

  it('shows a message when no market matches the search', async () => {
    renderWith(<MarketExplorer />);
    await screen.findByRole('link', { name: 'Will it rain?' });
    fireEvent.change(screen.getByLabelText('Search markets'), { target: { value: 'snow' } });
    expect(await screen.findByText('No market matches the filter')).toBeTruthy();
  });

  it('opens the market form', async () => {
    renderWith(<MarketExplorer />);
    fireEvent.click(await screen.findByRole('button', { name: 'Create market' }));
    expect(push).toHaveBeenCalledWith('/chain?name=truthcoin&tab=create');
  });
});

describe('MarketDetail', () => {
  it('quotes a buy with no password, and buys after a wrong then right password', async () => {
    const calls = renderWith(<MarketDetail marketId="m1" initialOutcome={null} />);
    fireEvent.change(await screen.findByLabelText('Shares to buy'), { target: { value: '1000' } });
    expect(await screen.findByText('660 sats')).toBeTruthy();
    expect(screen.getByText('Payout if Yes wins')).toBeTruthy();
    expect(screen.queryByText(/profit after fees/)).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Buy Yes' }));

    const dialog = await confirm('nope');
    expect(await within(dialog).findByText('wrong wallet password')).toBeTruthy();
    expect(calls.buys).toEqual([]);

    await confirm('kitpass');
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(calls.buys).toEqual([{ outcome: 1, shares: 1000, maxCost: 673n }]);
    expect(await screen.findByText('bbbbbbbbbbbbbbbb')).toBeTruthy();
    expect(calls.previews).toBeGreaterThan(0);
  });

  it('takes the miner fee out of the profit of a buy', async () => {
    renderWith(<MarketDetail marketId="m1" initialOutcome={null} />);
    fireEvent.change(await screen.findByLabelText('Shares to buy'), { target: { value: '10000' } });
    expect(await screen.findByText(/^\+2\D?400 sats profit after fees$/)).toBeTruthy();
  });

  it('sells the shares the address holds with a floor under the quote', async () => {
    const calls = renderWith(<MarketDetail marketId="m1" initialOutcome={1} />);
    fireEvent.click(await screen.findByRole('tab', { name: 'Sell' }));
    expect(await screen.findByText('you hold 1000')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Max' }));
    expect(await screen.findByText('298 sats')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Sell Yes' }));
    await confirm('kitpass');
    await waitFor(() => expect(calls.sells).toEqual([{ shares: 1000n, seller: 'tc1a', minProceeds: 293n }]));
  });
});

describe('Portfolio', () => {
  it('shows the value and the most the positions pay', async () => {
    renderWith(<Portfolio />);
    expect(await screen.findByText('Open positions', { selector: 'h2' })).toBeTruthy();
    expect(screen.getAllByText('650 sats').length).toBeGreaterThan(0);
    expect(screen.getAllByText('1 000 sats').length).toBeGreaterThan(0);
    expect(await screen.findByText('Will it rain?')).toBeTruthy();
  });

  it('opens the key import from the menu', async () => {
    renderWith(<Portfolio />);
    fireEvent.click(await screen.findByRole('button', { name: 'Portfolio menu' }));
    fireEvent.click(await screen.findByText('Import private key'));
    expect(await screen.findByRole('dialog', { name: 'Import private key' })).toBeTruthy();
  });
});

describe('SendVotecoinCard', () => {
  it('sends from the picked holder after the password', async () => {
    const calls = renderWith(
      <SendVotecoinCard
        holders={[
          { address: 'tc1big', votecoin: 900 },
          { address: 'tc1small', votecoin: 100 },
        ]}
      />,
    );
    fireEvent.change(screen.getByLabelText('To address'), { target: { value: 'tc1dest' } });
    fireEvent.change(screen.getByLabelText('Amount (Votecoin)'), { target: { value: '1000' } });
    expect(screen.getByText('The address holds 900 Votecoin.')).toBeTruthy();
    fireEvent.change(screen.getByLabelText('Amount (Votecoin)'), { target: { value: '400' } });
    fireEvent.click(screen.getByRole('button', { name: 'Send Votecoin' }));
    const dialog = await screen.findByRole('dialog');
    expect(within(dialog).getByText('600 Votecoin')).toBeTruthy();
    await confirm('kitpass');
    await waitFor(() => expect(calls.votecoin).toEqual([{ dest: 'tc1dest', units: 400n, sender: 'tc1big' }]));
  });
});
