import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { Channels } from '@/components/truthcoin-channels';
import { encodeWalletPassword, walletPasswordHeader } from '@/components/wallet-password';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/chain',
  useSearchParams: () => new URLSearchParams('name=truthcoin&tab=channels'),
}));

afterEach(cleanup);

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

const goodPassword = encodeWalletPassword('kitpass');

function renderChannels() {
  const calls = { propose: [] as unknown[], sign: [] as unknown[], store: [] as unknown[], reads: 0 };
  const guard = (header: string | null) => {
    if (header !== goodPassword) {
      throw new ConnectError('wrong wallet password', Code.PermissionDenied);
    }
  };
  const transport = createRouterTransport(({ service }) => {
    service(OrchestratorService, {
      getSidechainBalance: () => ({ confirmedSats: 0n }),
      getDatadirNetwork: () => ({ selectedId: 'regtest' }),
    });
    service(TruthcoinService, {
      channelListMine: (_req, ctx) => {
        calls.reads++;
        expect(ctx.requestHeader.get(walletPasswordHeader)).toBeNull();
        return { resultJson: JSON.stringify(channels) };
      },
      marketList: () => ({
        marketsJson: JSON.stringify([{ market_id: 'm1', title: market.title, outcome_count: 2, state: 'Trading', volume_sats: 0 }]),
      }),
      marketGet: () => ({ marketJson: JSON.stringify(market) }),
      getWalletAddresses: () => ({ addresses: ['tc1a'] }),
      channelPropose: (req, ctx) => {
        guard(ctx.requestHeader.get(walletPasswordHeader));
        calls.propose.push(JSON.parse(req.tradeJson));
        return { resultJson: JSON.stringify({ update: state(4, { sats: 994, shares: [0, 20] }), lock_in: state(5, { sats: 994, shares: [0, 20] }) }) };
      },
      channelSign: (req, ctx) => {
        guard(ctx.requestHeader.get(walletPasswordHeader));
        calls.sign.push(JSON.parse(req.stateJson));
        return { signedJson: JSON.stringify({ state: JSON.parse(req.stateJson), authorization: 'sig' }) };
      },
      channelStore: (req, ctx) => {
        guard(ctx.requestHeader.get(walletPasswordHeader));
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

async function confirm(password: string) {
  const dialog = await screen.findByRole('dialog');
  fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: password } });
  fireEvent.click(within(dialog).getByRole('button', { name: /^Confirm/ }));
  return dialog;
}

async function fillTrade() {
  fireEvent.change(await screen.findByLabelText('Shares'), { target: { value: '10' } });
  fireEvent.change(screen.getByLabelText('You pay (sats)'), { target: { value: '6' } });
  fireEvent.click(screen.getByRole('button', { name: 'Propose trade' }));
}

describe('Channels', () => {
  it('lists a channel with both sides', async () => {
    const calls = renderChannels();
    const card = await screen.findByRole('button', { name: /Will it rain\?/ });
    expect(within(card).getByText('Open')).toBeTruthy();
    expect(within(card).getByText('You')).toBeTruthy();
    expect(within(card).getByText('Them')).toBeTruthy();
    expect(calls.reads).toBeGreaterThan(0);
  });

  it('proposes a trade after the password and shows the outbox', async () => {
    const calls = renderChannels();
    await fillTrade();
    await confirm('kitpass');
    expect(await screen.findByText('Trade offer ready. Send it, then paste their answer below.')).toBeTruthy();
    expect(calls.propose).toEqual([{ outcome_index: 0, shares: 10, sats: 6, fee_payer: 'tc1a' }]);
    expect(calls.sign).toHaveLength(1);
    expect(screen.getByRole('button', { name: 'Copy message' })).toBeTruthy();
  });

  it('keeps the dialog open after a wrong password', async () => {
    const calls = renderChannels();
    await fillTrade();
    const dialog = await confirm('nope');
    expect(await within(dialog).findByText('wrong wallet password')).toBeTruthy();
    expect(screen.getByRole('dialog')).toBe(dialog);
    expect(calls.propose).toHaveLength(0);
  });

  it('reviews a pasted offer and accepts it', async () => {
    const calls = renderChannels();
    await screen.findByRole('button', { name: /Will it rain\?/ });
    const next = { sats: 994, shares: [0, 20] };
    const offer = { truthcoin_channel: 1, kind: 'propose', channel_id: 'c1', update: { state: state(4, next), authorization: 'x' }, lock_in: state(5, next) };
    fireEvent.change(screen.getByLabelText('Message from the other party'), { target: { value: JSON.stringify(offer) } });
    expect(await screen.findByText('They offer a trade')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Accept the trade' }));
    await confirm('kitpass');
    expect(await screen.findByText('Trade accepted. Send this back, then paste their last message.')).toBeTruthy();
    await waitFor(() => expect(calls.sign).toHaveLength(2));
    expect(calls.store).toHaveLength(1);
  });
});
