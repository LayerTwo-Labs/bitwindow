import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ChainMorePage } from '@/components/chain-more';
import { MarketDetail } from '@/components/truthcoin-market';
import { MarketExplorer } from '@/components/truthcoin-markets';
import { Portfolio } from '@/components/truthcoin-portfolio';
import { SendVotecoinPanel } from '@/components/truthcoin-voting';
import { BinaryStatusMsgSchema, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';
import { storeUnit, unitKey } from '@/lib/unit';

const push = vi.fn();
vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push, replace: vi.fn() }),
  usePathname: () => '/chain',
  useSearchParams: () => new URLSearchParams('name=truthcoin'),
}));

afterEach(() => {
  cleanup();
  push.mockReset();
  window.localStorage.removeItem(unitKey);
  previewMinerFee = undefined;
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

let failNext = false;
let previewMinerFee: number | undefined;

type Calls = { buys: unknown[]; sells: unknown[]; votecoin: unknown[]; previews: number };

function renderWith(node: React.ReactNode) {
  const calls: Calls = { buys: [], sells: [], votecoin: [], previews: 0 };
  const guard = () => {
    if (failNext) {
      failNext = false;
      throw new ConnectError('wallet is locked', Code.FailedPrecondition);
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
      marketBuyPreview: (req) => {
        calls.previews++;
        return {
          resultJson: JSON.stringify({
            cost_sats: Number(req.sharesAmount) * 0.66,
            trading_fee_sats: 10,
            new_price: 0.7,
            miner_fee_sats: previewMinerFee,
          }),
        };
      },
      marketSellPreview: () => {
        return { resultJson: JSON.stringify({ proceeds_sats: 300, trading_fee_sats: 2, net_proceeds_sats: 298, new_price: 0.6 }) };
      },
      marketBuy: (req) => {
        guard();
        calls.buys.push({ outcome: req.outcomeIndex, shares: req.sharesAmount, maxCost: req.maxCost });
        return { resultJson: JSON.stringify({ txid: 'b'.repeat(64) }) };
      },
      marketSell: (req) => {
        guard();
        calls.sells.push({ shares: req.sharesAmount, seller: req.sellerAddress, minProceeds: req.minProceeds });
        return { resultJson: JSON.stringify({ txid: 'c'.repeat(64) }) };
      },
      transferVotecoin: (req) => {
        guard();
        calls.votecoin.push({ dest: req.dest, units: req.votecoinUnits, sender: req.sender });
        return { txid: 'd'.repeat(64) };
      },
    });
  });
  render(<RpcProvider transport={transport}>{node}</RpcProvider>);
  return calls;
}

async function confirm(title: string, fail = false) {
  const panel = await screen.findByRole('region', { name: title });
  failNext = fail;
  fireEvent.click(within(panel).getByRole('button', { name: /^Confirm/ }));
  return panel;
}

function Running({ running, children }: { running: boolean; children: React.ReactNode }) {
  const queryClient = useQueryClient();
  useState(() => queryClient.setQueryData(keys.binaries, [create(BinaryStatusMsgSchema, { name: 'truthcoin', running, connected: running, slot: 13 })]));
  return children;
}

describe('the Truthcoin More page', () => {
  it('lists the Truthcoin pages and opens one', async () => {
    renderWith(
      <Running running>
        <ChainMorePage name="truthcoin" />
      </Running>,
    );
    const group = await screen.findByRole('region', { name: 'Truthcoin' });
    expect(within(group).getAllByRole('button').map((b) => b.textContent)).toEqual(['Markets', 'Portfolio', 'Voting', 'Channels', 'Console']);
    fireEvent.click(within(group).getByRole('button', { name: 'Voting' }));
    expect(push).toHaveBeenCalledWith('/chain?name=truthcoin&tab=voting');
  });

  it('opens no page while the node is stopped', async () => {
    renderWith(
      <Running running={false}>
        <ChainMorePage name="truthcoin" />
      </Running>,
    );
    const group = await screen.findByRole('region', { name: 'Truthcoin' });
    fireEvent.click(within(group).getByText('Markets'));
    expect(push).not.toHaveBeenCalled();
  });
});

describe('MarketExplorer', () => {
  it('shows the market row with its price and opens the market', async () => {
    renderWith(<MarketExplorer />);
    const list = await screen.findByRole('list', { name: 'Open Markets' });
    const row = await within(list).findByRole('button', { name: /Will it rain\?.*65%.*Yes/ });
    fireEvent.click(row);
    expect(push).toHaveBeenCalledWith('/chain?name=truthcoin&tab=markets&market=m1');
  });

  it('opens the row menu on a right click and buys an outcome', async () => {
    renderWith(<MarketExplorer />);
    const list = await screen.findByRole('list', { name: 'Open Markets' });
    const row = await within(list).findByRole('button', { name: /Will it rain\?.*65%.*Yes/ });
    fireEvent.contextMenu(row);
    const menu = screen.getByRole('menu');
    expect(within(menu).getAllByRole('menuitem').map((item) => item.textContent)).toEqual(['Buy Yes', 'Buy No', 'Trade']);
    fireEvent.click(within(menu).getByRole('menuitem', { name: 'Buy No' }));
    expect(push).toHaveBeenCalledWith('/chain?name=truthcoin&tab=markets&market=m1&outcome=0');
  });

  it('shows a message when no market matches the search', async () => {
    renderWith(<MarketExplorer />);
    await screen.findByRole('list', { name: 'Open Markets' });
    fireEvent.click(screen.getByRole('button', { name: 'Search' }));
    fireEvent.change(screen.getByPlaceholderText('Search markets'), { target: { value: 'snow' } });
    expect(await screen.findByText('No market matches the filter')).toBeTruthy();
  });

  it('opens the market form', async () => {
    renderWith(<MarketExplorer />);
    fireEvent.click(await screen.findByRole('button', { name: /^Create Market/ }));
    expect(push).toHaveBeenCalledWith('/chain?name=truthcoin&tab=create');
  });
});

describe('MarketDetail', () => {
  it('quotes a buy, and buys after a failed try', async () => {
    storeUnit('subunit');
    const calls = renderWith(<MarketDetail marketId="m1" initialOutcome={1} />);
    fireEvent.change(await screen.findByLabelText('Shares to buy'), { target: { value: '1000' } });
    expect(await screen.findByText('660 szats')).toBeTruthy();
    expect(screen.getByText('Payout If Yes Wins')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Buy Yes' }));

    const panel = await confirm('Buy Yes', true);
    expect(await within(panel).findByText('Wallet is locked')).toBeTruthy();
    expect(calls.buys).toEqual([]);

    await confirm('Buy Yes');
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Buy Yes' })).toBeNull());
    expect(calls.buys).toEqual([{ outcome: 1, shares: 1000, maxCost: 673n }]);
    expect(screen.getByRole('region', { name: 'Trade' })).toBeTruthy();
    expect(calls.previews).toBeGreaterThan(0);
  });

  it('takes the miner fee out of the profit of a buy', async () => {
    storeUnit('subunit');
    renderWith(<MarketDetail marketId="m1" initialOutcome={1} />);
    fireEvent.change(await screen.findByLabelText('Shares to buy'), { target: { value: '10000' } });
    expect(await screen.findByText(/^\+2\D?400 szats$/)).toBeTruthy();
  });

  it('takes the miner fees of the quote out of the profit and the balance of a buy', async () => {
    storeUnit('subunit');
    previewMinerFee = 20_000;
    renderWith(<MarketDetail marketId="m1" initialOutcome={1} />);
    const field = await screen.findByLabelText('Shares to buy');
    fireEvent.change(field, { target: { value: '100000' } });
    expect(await screen.findByText(/^\+14\D?000 szats$/)).toBeTruthy();
    expect(screen.queryByText('The total cost is above the wallet balance.')).toBeNull();
    fireEvent.change(field, { target: { value: '1470000' } });
    expect(await screen.findByText('The total cost is above the wallet balance.')).toBeTruthy();
  });

  it('sells the shares the address holds with a floor under the quote', async () => {
    storeUnit('subunit');
    const calls = renderWith(<MarketDetail marketId="m1" initialOutcome={1} />);
    fireEvent.click(await screen.findByRole('tab', { name: 'Sell' }));
    expect(await screen.findByText('You hold 1,000 shares')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Max' }));
    expect(await screen.findByText('298 szats')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Sell Yes' }));
    await confirm('Sell Yes');
    await waitFor(() => expect(calls.sells).toEqual([{ shares: 1000n, seller: 'tc1a', minProceeds: 293n }]));
  });

  it('sells a position of the positions card', async () => {
    renderWith(<MarketDetail marketId="m1" initialOutcome={null} />);
    fireEvent.click(await screen.findByRole('button', { name: /1,000 Yes shares/ }));
    expect(await screen.findByText('You hold 1,000 shares')).toBeTruthy();
  });
});

describe('Portfolio', () => {
  it('shows the value and the most the positions pay', async () => {
    storeUnit('subunit');
    renderWith(<Portfolio />);
    expect(await screen.findByRole('list', { name: 'Open Positions' })).toBeTruthy();
    expect(screen.getByText('650 szats')).toBeTruthy();
    expect(screen.getByText('Pays at most 1 000 szats')).toBeTruthy();
    expect(await screen.findByText('Will it rain?')).toBeTruthy();
  });

  it('opens a position and its sell', async () => {
    renderWith(<Portfolio />);
    fireEvent.click(await screen.findByRole('button', { name: /Will it rain\?/ }));
    const panel = await screen.findByRole('region', { name: 'Your Position' });
    fireEvent.click(within(panel).getByRole('button', { name: 'Sell' }));
    expect(await screen.findByText('You hold 1,000 shares')).toBeTruthy();
  });

  it('opens the key import', async () => {
    renderWith(<Portfolio />);
    fireEvent.click(await screen.findByRole('button', { name: /^Import Private Key/ }));
    expect(await screen.findByRole('region', { name: 'Import Private Key' })).toBeTruthy();
  });
});

describe('SendVotecoinPanel', () => {
  it('sends from the picked holder after the confirm', async () => {
    const calls = renderWith(
      <SendVotecoinPanel
        holders={[
          { address: 'tc1big', votecoin: 900 },
          { address: 'tc1small', votecoin: 100 },
        ]}
        holdersError={null}
        onClose={() => {}}
      />,
    );
    fireEvent.change(screen.getByLabelText('To Address'), { target: { value: 'tc1dest' } });
    fireEvent.change(screen.getByLabelText('Amount'), { target: { value: '1000' } });
    expect(screen.getByText('The address holds 900 Votecoin.')).toBeTruthy();
    fireEvent.change(screen.getByLabelText('Amount'), { target: { value: '400' } });
    fireEvent.click(screen.getByRole('button', { name: 'Send Votecoin' }));
    const panel = await screen.findByRole('region', { name: 'Send Votecoin' });
    expect(within(panel).getByText('600 Votecoin')).toBeTruthy();
    await confirm('Send Votecoin');
    await waitFor(() => expect(calls.votecoin).toEqual([{ dest: 'tc1dest', units: 400n, sender: 'tc1big' }]));
  });
});
