import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { Channels } from '@/components/truthcoin-channels';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';
import { RpcProvider } from '@/lib/rpc';
import { storeUnit, unitKey } from '@/lib/unit';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/chain',
  useSearchParams: () => new URLSearchParams('name=truthcoin&tab=channels'),
}));

afterEach(() => {
  cleanup();
  window.localStorage.removeItem(unitKey);
});

const market = {
  market_id: 'm1',
  title: 'Will it rain?',
  description: '',
  state: 'Trading',
  creator_address: 'tc1maker',
  trading_fee_rate: 0.005,
  tags: [],
  total_volume_sats: 0,
  dimensions: [{ decision_id: 'd1', name: 'Rain', kind: { type: 'binary' } }],
  outcomes: [
    { outcome_index: 0, name: 'Rain: No', price: 0.35, coordinates: [0] },
    { outcome_index: 1, name: 'Rain: Yes', price: 0.65, coordinates: [1] },
  ],
};

const state = (number: number, mine = { sats: 1000, shares: [0, 10] }) => ({
  channel_id: 'c1',
  number,
  type: 'Update',
  balances: [mine, { sats: 500, shares: [5, 0] }],
});

const channels = {
  channels: [
    {
      channel_id: 'c1',
      party: 'tc1a',
      channel: { parties: ['tc1a', 'tc1b'], market_id: 'm1', window: 144, step_fee_sats: 5, reserve_sats: 100, opening: state(1).balances },
      agreed: state(3),
      record: { held: [{ state: state(3), authorization: 'z' }], signed: [state(3)] },
    },
  ],
  pending_opens: [],
};

let failNext = false;

function renderChannels() {
  const calls = { propose: [] as unknown[], sign: [] as unknown[], store: [] as unknown[], reads: 0 };
  const guard = () => {
    if (failNext) {
      failNext = false;
      throw new ConnectError('wallet is locked', Code.FailedPrecondition);
    }
  };
  const transport = createRouterTransport(({ service }) => {
    service(OrchestratorService, {
      getSidechainBalance: () => ({ confirmedSats: 0n }),
      getDatadirNetwork: () => ({ selectedId: 'regtest' }),
    });
    service(TruthcoinService, {
      channelListMine: () => {
        calls.reads++;
        return { resultJson: JSON.stringify(channels) };
      },
      marketList: () => ({
        marketsJson: JSON.stringify([{ market_id: 'm1', title: market.title, outcome_count: 2, state: 'Trading', volume_sats: 0 }]),
      }),
      marketGet: () => ({ marketJson: JSON.stringify(market) }),
      getWalletAddresses: () => ({ addresses: ['tc1a'] }),
      channelPropose: (req) => {
        guard();
        calls.propose.push(JSON.parse(req.tradeJson));
        return { resultJson: JSON.stringify({ update: state(4, { sats: 994, shares: [0, 20] }), lock_in: state(5, { sats: 994, shares: [0, 20] }) }) };
      },
      channelSign: (req) => {
        guard();
        calls.sign.push(JSON.parse(req.stateJson));
        return { signedJson: JSON.stringify({ state: JSON.parse(req.stateJson), authorization: 'sig' }) };
      },
      channelStore: (req) => {
        guard();
        calls.store.push(JSON.parse(req.signedStateJson));
        return { guilty: false };
      },
    });
  });
  render(
    <RpcProvider transport={transport}>
      <Channels />
    </RpcProvider>,
  );
  return calls;
}

async function openChannel() {
  const list = await screen.findByRole('list', { name: 'Your Channels' });
  fireEvent.click(within(list).getByRole('button', { name: /Will it rain\?/ }));
  return screen.findByRole('region', { name: 'Channel' });
}

async function confirm(title: string, fail = false) {
  const panel = await screen.findByRole('region', { name: title });
  failNext = fail;
  fireEvent.click(within(panel).getByRole('button', { name: /^Confirm/ }));
  return panel;
}

async function fillTrade() {
  const channel = await openChannel();
  fireEvent.click(within(channel).getByRole('button', { name: 'Propose Trade' }));
  const trade = await screen.findByRole('region', { name: 'Trade' });
  fireEvent.change(within(trade).getByLabelText('Shares'), { target: { value: '10' } });
  fireEvent.change(within(trade).getByLabelText('You Pay (sats)'), { target: { value: '6' } });
  fireEvent.click(within(trade).getByRole('button', { name: 'Propose Trade' }));
}

describe('Channels', () => {
  it('lists a channel with its status and side', async () => {
    storeUnit('subunit');
    const calls = renderChannels();
    const list = await screen.findByRole('list', { name: 'Your Channels' });
    const row = within(list).getByRole('button', { name: /Will it rain\?/ });
    expect(within(row).getByText('Open · 1 trade · with tc1b')).toBeTruthy();
    expect(within(row).getByText('1 000')).toBeTruthy();
    expect(screen.getByText('1 open · 1 000 szats')).toBeTruthy();
    expect(calls.reads).toBeGreaterThan(0);
  });

  it('shows both sides in the channel panel', async () => {
    storeUnit('subunit');
    renderChannels();
    const panel = await openChannel();
    expect(within(panel).getByText('1 000 szats')).toBeTruthy();
    expect(within(panel).getByText('You hold · 10 Yes')).toBeTruthy();
    expect(within(panel).getByText('500 sats · 5 No')).toBeTruthy();
    expect(within(panel).getByRole('button', { name: /Close Together/ })).toBeTruthy();
  });

  it('proposes a trade after the confirm and shows the outbox', async () => {
    const calls = renderChannels();
    await fillTrade();
    await confirm('Propose Trade');
    expect(await screen.findByText('Trade offer ready. Send it, then paste their answer below.')).toBeTruthy();
    expect(calls.propose).toEqual([{ outcome_index: 0, shares: 10, sats: 6, fee_payer: 'tc1a' }]);
    expect(calls.sign).toHaveLength(1);
    const channel = await screen.findByRole('region', { name: 'Channel' });
    expect(within(channel).getByRole('button', { name: /Copy Message/ })).toBeTruthy();
  });

  it('keeps the confirm panel open after a failed call', async () => {
    const calls = renderChannels();
    await fillTrade();
    const panel = await confirm('Propose Trade', true);
    expect(await within(panel).findByText('Wallet is locked')).toBeTruthy();
    expect(screen.getByRole('region', { name: 'Propose Trade' })).toBe(panel);
    expect(calls.sign).toHaveLength(0);
  });

  it('reviews a pasted offer and accepts it', async () => {
    const calls = renderChannels();
    await screen.findByRole('list', { name: 'Your Channels' });
    const next = { sats: 994, shares: [0, 20] };
    const offer = { truthcoin_channel: 1, kind: 'propose', channel_id: 'c1', update: { state: state(4, next), authorization: 'x' }, lock_in: state(5, next) };
    fireEvent.change(screen.getByPlaceholderText('Paste a message from the other party'), { target: { value: JSON.stringify(offer) } });
    expect(await screen.findByText('They Offer a Trade')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Accept the Trade' }));
    expect(await screen.findByText('Trade accepted. Send this back, then paste their last message.')).toBeTruthy();
    await waitFor(() => expect(calls.sign).toHaveLength(2));
    expect(calls.store).toHaveLength(1);
  });

  it('refuses a restore of text that is no backup', async () => {
    renderChannels();
    await screen.findByRole('list', { name: 'Your Channels' });
    fireEvent.click(screen.getByRole('button', { name: 'More Actions' }));
    expect(screen.getAllByRole('menuitem').map((m) => m.textContent)).toEqual(['Refresh', 'Back Up Records', 'Restore Records']);
    fireEvent.click(screen.getByRole('menuitem', { name: 'Restore Records' }));
    const panel = await screen.findByRole('region', { name: 'Restore Records' });
    fireEvent.change(within(panel).getByPlaceholderText('Paste the backup text'), { target: { value: 'hello' } });
    fireEvent.click(within(panel).getByRole('button', { name: 'Restore Records' }));
    expect(await within(panel).findByText('Copy the backup text first, then restore.')).toBeTruthy();
  });
});
