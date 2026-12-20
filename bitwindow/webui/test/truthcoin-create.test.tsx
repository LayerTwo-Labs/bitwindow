import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { MarketCreate } from '@/components/truthcoin-create';
import { encodeWalletPassword, walletPasswordHeader } from '@/components/wallet-password';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/chain',
  useSearchParams: () => new URLSearchParams('name=truthcoin&tab=create'),
}));

afterEach(cleanup);

const goodPassword = encodeWalletPassword('kitpass');

type Created = { dimensions: unknown; initialLiquidity?: bigint; beta?: number; tradingFee?: number; maxListingFeeSats?: bigint };

function renderCreate() {
  const calls: { created: Created[]; calculations: number } = { created: [], calculations: 0 };
  const transport = createRouterTransport(({ service }) => {
    service(TruthcoinService, {
      slotList: () => ({ slotsJson: '[]' }),
      listOpenPeriods: (_req, ctx) => {
        expect(ctx.requestHeader.get(walletPasswordHeader)).toBeNull();
        return {
          periodsJson: JSON.stringify([
            { period_index: 5, cheapest_available_slot_sats: 1000, cheapest_available_tier: 0, slots_available_by_tier: [3, 4, 4, 4, 4] },
          ]),
        };
      },
      calculateInitialLiquidity: (req, ctx) => {
        expect(ctx.requestHeader.get(walletPasswordHeader)).toBeNull();
        calls.calculations++;
        return {
          resultJson: JSON.stringify({ beta: req.beta, num_outcomes: req.numOutcomes, initial_liquidity_sats: 4852, min_treasury_sats: 4852 }),
        };
      },
      marketCreate: (req, ctx) => {
        if (ctx.requestHeader.get(walletPasswordHeader) !== goodPassword) {
          throw new ConnectError('wrong wallet password', Code.PermissionDenied);
        }
        calls.created.push({
          dimensions: JSON.parse(req.dimensions),
          initialLiquidity: req.initialLiquidity,
          beta: req.beta,
          tradingFee: req.tradingFee,
          maxListingFeeSats: req.maxListingFeeSats,
        });
        return { txid: 'e'.repeat(64) };
      },
    });
  });
  render(
    <RpcProvider transport={transport}>
      <MarketCreate />
    </RpcProvider>,
  );
  return calls;
}

async function fillQuestion() {
  fireEvent.change(screen.getByLabelText('Title'), { target: { value: 'Will it rain?' } });
  fireEvent.change(screen.getByLabelText('Resolution text'), { target: { value: 'Rain at noon.' } });
  await screen.findByRole('option', { name: 'Period 5 · 1000 sats · 3 slots' });
  fireEvent.change(screen.getByLabelText('Header'), { target: { value: 'Rain' } });
}

async function confirm(password: string) {
  const dialog = await screen.findByRole('dialog');
  fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: password } });
  fireEvent.click(within(dialog).getByRole('button', { name: /^Confirm/ }));
  return dialog;
}

describe('MarketCreate', () => {
  it('creates a binary market after the password, and keeps the dialog open on a wrong one', async () => {
    const calls = renderCreate();
    await fillQuestion();
    const create = screen.getByRole('button', { name: 'Create market' }) as HTMLButtonElement;
    expect(create.disabled).toBe(false);
    fireEvent.click(create);

    const dialog = await confirm('nope');
    expect(await within(dialog).findByText('wrong wallet password')).toBeTruthy();
    expect(screen.getByRole('dialog')).toBeTruthy();
    expect(calls.created).toEqual([]);

    await confirm('kitpass');
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(calls.created).toEqual([
      {
        dimensions: [{ type: 'new', period_index: 5, decision_type: 'binary', header: 'Rain' }],
        initialLiquidity: 100000n,
        beta: undefined,
        tradingFee: 0.005,
        maxListingFeeSats: 1000n,
      },
    ]);
    expect(await screen.findByText('eeeeeeeeeeeeeeee')).toBeTruthy();
    expect((screen.getByLabelText('Title') as HTMLInputElement).value).toBe('');
  });

  it('needs Calculate cost before Create in beta mode', async () => {
    const calls = renderCreate();
    await fillQuestion();
    fireEvent.click(screen.getByRole('tab', { name: 'Advanced (β)' }));
    const create = screen.getByRole('button', { name: 'Create market' }) as HTMLButtonElement;
    expect(create.disabled).toBe(true);
    expect(screen.getByText('Total cost unknown')).toBeTruthy();

    fireEvent.click(screen.getByRole('button', { name: 'Calculate cost' }));
    await waitFor(() => expect(create.disabled).toBe(false));
    expect(calls.calculations).toBe(1);
    expect(screen.getByText('Locked in the market')).toBeTruthy();

    fireEvent.change(screen.getByLabelText('Liquidity β'), { target: { value: '9' } });
    expect(create.disabled).toBe(true);
  });

  it('shows the step error of a scaled decision and blocks Create', async () => {
    renderCreate();
    await fillQuestion();
    fireEvent.click(screen.getByRole('tab', { name: 'Scaled' }));
    fireEvent.change(screen.getByLabelText('Max'), { target: { value: '10' } });
    fireEvent.change(screen.getByLabelText('Increment'), { target: { value: '3' } });
    expect(screen.getByText('Max minus min must be a whole number of increments.')).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Create market' }) as HTMLButtonElement).disabled).toBe(true);
  });
});
