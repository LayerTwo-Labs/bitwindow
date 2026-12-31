import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { MarketCreate } from '@/components/truthcoin-create';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/chain',
  useSearchParams: () => new URLSearchParams('name=truthcoin&tab=create'),
}));

afterEach(cleanup);

let failNext = false;

type Created = { dimensions: unknown; initialLiquidity?: bigint; beta?: number; tradingFee?: number; maxListingFeeSats?: bigint };

function renderCreate() {
  const calls: { created: Created[]; calculations: number } = { created: [], calculations: 0 };
  const transport = createRouterTransport(({ service }) => {
    service(TruthcoinService, {
      slotList: () => ({ slotsJson: '[]' }),
      listOpenPeriods: () => {
        return {
          periodsJson: JSON.stringify([
            { period_index: 5, cheapest_available_slot_sats: 1000, cheapest_available_tier: 0, slots_available_by_tier: [3, 4, 4, 4, 4] },
          ]),
        };
      },
      calculateInitialLiquidity: (req) => {
        calls.calculations++;
        return {
          resultJson: JSON.stringify({ beta: req.beta, num_outcomes: req.numOutcomes, initial_liquidity_sats: 4852, min_treasury_sats: 4852 }),
        };
      },
      marketCreate: (req) => {
        if (failNext) {
          failNext = false;
          throw new ConnectError('wallet is locked', Code.FailedPrecondition);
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

const panel = (name: string) => screen.getByRole('region', { name });

function pick(select: string, option: string, scope: HTMLElement = document.body) {
  fireEvent.click(within(scope).getByRole('button', { name: select }));
  fireEvent.click(screen.getByRole('menuitem', { name: option }));
}

async function fillQuestion() {
  fireEvent.change(screen.getByLabelText('Title'), { target: { value: 'Will it rain?' } });
  fireEvent.change(screen.getByLabelText('Resolution Text'), { target: { value: 'Rain at noon.' } });
  fireEvent.click(screen.getByRole('button', { name: /Add New Decision/ }));
  const form = within(panel('Add Decision'));
  await form.findByText('Period 5 · 1000 sats · 3 slots');
  fireEvent.change(form.getByLabelText('Header'), { target: { value: 'Rain' } });
  return form;
}

async function decisionDone(form: ReturnType<typeof within>) {
  fireEvent.click(form.getByRole('button', { name: 'Done' }));
  return within(await screen.findByRole('region', { name: 'Preview' }));
}

describe('MarketCreate', () => {
  it('creates a binary market, and keeps the confirm step open on a failed try', async () => {
    const calls = renderCreate();
    expect(panel('Preview')).toBeTruthy();
    const preview = await decisionDone(await fillQuestion());
    expect(screen.getByRole('button', { name: /^Rain/ })).toBeTruthy();
    const create = preview.getByRole('button', { name: 'Create Market' }) as HTMLButtonElement;
    expect(create.disabled).toBe(false);
    fireEvent.click(create);

    const step = within(panel('Create Market'));
    expect(step.getByText('You Pay')).toBeTruthy();
    failNext = true;
    fireEvent.click(step.getByRole('button', { name: 'Confirm Create' }));
    expect(await step.findByText('Wallet is locked')).toBeTruthy();
    expect(calls.created).toEqual([]);

    fireEvent.click(step.getByRole('button', { name: 'Confirm Create' }));
    expect(await screen.findByText(`Market created: ${'e'.repeat(16)}`)).toBeTruthy();
    expect(calls.created).toEqual([
      {
        dimensions: [{ type: 'new', period_index: 5, decision_type: 'binary', header: 'Rain' }],
        initialLiquidity: 100000n,
        beta: undefined,
        tradingFee: 0.005,
        maxListingFeeSats: 1000n,
      },
    ]);
    expect((screen.getByLabelText('Title') as HTMLInputElement).value).toBe('');
  });

  it('needs Calculate Cost before Create in beta mode', async () => {
    const calls = renderCreate();
    const preview = await decisionDone(await fillQuestion());
    pick('Method', 'Advanced (β)');
    expect(preview.queryByRole('button', { name: 'Create Market' })).toBeNull();
    expect(preview.getByText('Press Calculate Cost to read the subsidy.')).toBeTruthy();

    fireEvent.click(preview.getByRole('button', { name: 'Calculate Cost' }));
    const create = (await preview.findByRole('button', { name: 'Create Market' })) as HTMLButtonElement;
    expect(create.disabled).toBe(false);
    expect(calls.calculations).toBe(1);
    expect(preview.getByText('Locked in the Market')).toBeTruthy();

    fireEvent.change(screen.getByLabelText('Liquidity β'), { target: { value: '9' } });
    expect(preview.getByRole('button', { name: 'Calculate Cost' })).toBeTruthy();
  });

  it('shows the step error of a scaled decision and blocks Done and Create', async () => {
    renderCreate();
    const form = await fillQuestion();
    pick('Type', 'Scaled', panel('Add Decision'));
    fireEvent.change(form.getByLabelText('Max'), { target: { value: '10' } });
    fireEvent.change(form.getByLabelText('Increment'), { target: { value: '3' } });
    expect(form.getAllByText('Max minus min must be a whole number of increments.').length).toBeGreaterThan(0);
    expect((form.getByRole('button', { name: 'Done' }) as HTMLButtonElement).disabled).toBe(true);

    fireEvent.click(screen.getByRole('button', { name: 'Preview' }));
    expect((within(panel('Preview')).getByRole('button', { name: 'Create Market' }) as HTMLButtonElement).disabled).toBe(true);
  });

  it('takes a category decision with one field for each option', async () => {
    const calls = renderCreate();
    const form = await fillQuestion();
    pick('Type', 'Category', panel('Add Decision'));
    expect((form.getByRole('button', { name: 'Done' }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.change(form.getByPlaceholderText('Option 1'), { target: { value: 'Red, dark' } });
    fireEvent.change(form.getByPlaceholderText('Option 2'), { target: { value: 'Blue' } });
    fireEvent.click(form.getByRole('button', { name: 'Add Option' }));
    fireEvent.change(form.getByPlaceholderText('Option 3'), { target: { value: 'Green' } });
    const preview = await decisionDone(form);
    expect(screen.getByText('Category · Period 5')).toBeTruthy();
    expect(preview.getByText('3')).toBeTruthy();

    fireEvent.click(preview.getByRole('button', { name: 'Create Market' }));
    fireEvent.click(within(panel('Create Market')).getByRole('button', { name: 'Confirm Create' }));
    await waitFor(() => expect(calls.created).toHaveLength(1));
    expect(calls.created[0].dimensions).toEqual([
      { type: 'new', period_index: 5, decision_type: 'category', header: 'Rain', option_labels: ['Red, dark', 'Blue', 'Green'] },
    ]);
  });
});
