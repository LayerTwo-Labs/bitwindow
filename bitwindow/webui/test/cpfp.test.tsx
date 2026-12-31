import { create, type MessageInitShape } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { CpfpPanel } from '@/components/bump-fee';
import { L1Overview } from '@/components/l1-overview';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import {
  PreviewBumpFeeResponseSchema,
  type PreviewCpfpRequest,
  PreviewCpfpResponseSchema,
  TransactionEntrySchema,
  WalletManagerService,
  WalletMetadataSchema,
} from '@/gen/walletmanager/v1/walletmanager_pb';
import { bumpFeeChoices, canAccelerate, reasonSentence, signsAlone, typedFeeRate } from '@/lib/cpfp';
import { groupTransactions } from '@/lib/l1';
import { RpcProvider } from '@/lib/rpc';
import { bitcoin } from '@/lib/ticker';
import { notesAndBook } from './label-services';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

const parent = 'a'.repeat(64);
const child = 'c'.repeat(64);

function incoming(extra: Omit<MessageInitShape<typeof TransactionEntrySchema>, '$typeName'> = {}) {
  return create(TransactionEntrySchema, { txid: parent, category: 'receive', address: 'me', amountSats: 50_000n, time: 100n, ...extra });
}

describe('cpfp logic', () => {
  it('reads who signs from the wallet', () => {
    expect(signsAlone(undefined)).toBe(true);
    expect(signsAlone(create(WalletMetadataSchema, {}))).toBe(true);
    expect(signsAlone(create(WalletMetadataSchema, { watchOnly: true }))).toBe(false);
    const multisig = (held: number) =>
      create(WalletMetadataSchema, {
        multisig: { m: 2, n: 3, cosigners: [{ held: held > 0 }, { held: held > 1 }, { held: false }] },
      });
    expect(signsAlone(multisig(1))).toBe(false);
    expect(signsAlone(multisig(2))).toBe(true);
  });

  it('accelerates only an unconfirmed payment in the mempool', () => {
    const [tx] = groupTransactions([incoming()]);
    expect(canAccelerate(tx, true)).toBe(true);
    expect(canAccelerate(tx, false)).toBe(false);
    expect(canAccelerate(groupTransactions([incoming({ confirmations: 1 })])[0], true)).toBe(false);
    expect(canAccelerate(groupTransactions([incoming({ abandoned: true })])[0], true)).toBe(false);
    expect(canAccelerate(groupTransactions([incoming({ notInMempool: true })])[0], true)).toBe(false);
    const [send] = groupTransactions([create(TransactionEntrySchema, { txid: 's', category: 'send', amountSats: -5n })]);
    expect(canAccelerate(send, true)).toBe(false);
  });

  it('reads a typed fee rate as Flutter does', () => {
    expect(typedFeeRate('', 'sat/vB')).toEqual({ rate: null, error: null });
    expect(typedFeeRate(' 12 ', 'sat/vB')).toEqual({ rate: 12, error: null });
    for (const bad of ['0', '-3', '1.5', 'abc']) {
      expect(typedFeeRate(bad, 'sat/vB')).toEqual({ rate: null, error: 'Type a fee rate of 1 sat/vB or more.' });
    }
  });

  it('writes a backend reason as a sentence', () => {
    expect(reasonSentence('  fee rate too low ')).toBe('Fee rate too low.');
    expect(reasonSentence('Done.')).toBe('Done.');
    expect(reasonSentence(' ')).toBe('');
  });

  it('offers CPFP from the bump-fee flow as Flutter does', () => {
    const bump = (extra: Omit<MessageInitShape<typeof PreviewBumpFeeResponseSchema>, '$typeName'>) =>
      bumpFeeChoices(create(PreviewBumpFeeResponseSchema, { reason: 'cannot replace', ...extra }));

    const self = bump({ canReplace: false, outputs: [{ isMine: true }] });
    expect(self).toEqual({ showReplace: false, showAccelerate: true, reason: 'Cannot replace. We suggest CPFP instead.' });

    expect(bump({ canReplace: true, outputs: [{ isMine: true }] }).showAccelerate).toBe(true);
    expect(bump({ canReplace: true, outputs: [{ isMine: true, isChange: true }] }).showAccelerate).toBe(false);

    expect(bump({ canReplace: false, outputs: [{ address: 'x' }] }).reason).toBe(
      'Cannot replace. This wallet owns no output of it, so CPFP cannot speed it up either.',
    );
    expect(bump({ canReplace: false, notInMempool: true, outputs: [{ isMine: true }] }).reason).toBe(
      'Cannot replace. The node dropped it from its mempool, so CPFP cannot speed it up either. Send it again first.',
    );
    expect(bump({ canReplace: false, childReason: 'the output is locked', outputs: [{ isMine: true }] }).reason).toBe(
      'Cannot replace. CPFP cannot speed it up either, because the output is locked.',
    );
    expect(bump({ canReplace: false, hasChild: true, outputs: [{ isMine: true, spent: true }] }).reason).toBe(
      'Cannot replace. Bump the fee of that transaction instead.',
    );
    expect(bump({ reason: '', canReplace: true, outputs: [{ isChange: true, isMine: true }] }).reason).toBe('');
  });
});

type Preview = Omit<MessageInitShape<typeof PreviewCpfpResponseSchema>, '$typeName'>;

const plan = (rate: bigint, extra: Preview = {}) =>
  create(PreviewCpfpResponseSchema, {
    parentVout: 1,
    parentValueSats: 50_000_000n,
    childVsizeVbytes: 110n,
    childFeeSats: 361n * rate,
    amountBackSats: 50_000_000n - 361n * rate,
    paidForCount: 1,
    paidForFeeSats: 141n,
    paidForVsizeVbytes: 141n,
    packageFeeRateSatVb: Number(rate),
    targetFeeRate: rate,
    suggestedFeeRate: 2n,
    ...extra,
  });

function setupPanel({
  preview = (req: PreviewCpfpRequest) => plan(req.targetFeeRate || 2n),
  estimate = 7.2,
}: { preview?: (req: PreviewCpfpRequest) => ReturnType<typeof plan>; estimate?: number } = {}) {
  const previews: bigint[] = [];
  const creates: { vout: number; rate: bigint }[] = [];
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      previewCpfp(req) {
        previews.push(req.targetFeeRate);
        expect(req.parentTxid).toBe(parent);
        return preview(req);
      },
      estimateFee: () => ({ satPerVbyte: estimate }),
      createCpfp(req) {
        creates.push({ vout: req.parentVout, rate: req.targetFeeRate });
        if (creates.length === 1) {
          throw new ConnectError('insufficient funds', Code.Internal);
        }
        return { childTxid: child };
      },
    });
  });
  const onClose = vi.fn();
  const onAccelerated = vi.fn();
  render(
    <RpcProvider transport={transport}>
      <CpfpPanel txid={parent} ticker={bitcoin} onClose={onClose} onAccelerated={onAccelerated} />
    </RpcProvider>,
  );
  const panel = screen.getByRole('region', { name: 'Accelerate (CPFP)' });
  const button = () => within(panel).getByRole('button', { name: 'Accelerate' }) as HTMLButtonElement;
  return { previews, creates, onClose, onAccelerated, panel, button };
}

describe('CpfpPanel', () => {
  it('shows the preview of the backend rate', async () => {
    const { panel, button } = setupPanel();
    expect(await within(panel).findByText('Child Fee')).toBeTruthy();
    const text = panel.textContent ?? '';
    expect(text).toContain('1 unconfirmed transaction · 141 vB');
    expect(text).toContain('0.0000,0141 BTC · 1.0 sat/vB');
    expect(text).toContain('0.0000,0722 BTC · 110 vB');
    expect(text).toContain('0.4999,9278 BTC');
    expect(text).toContain('2.0 sat/vB');
    expect((screen.getByLabelText('Fee Rate') as HTMLInputElement).value).toBe('2');
    expect(button().disabled).toBe(false);
  });

  it('prices a typed rate and blocks a bad one', async () => {
    const { panel, previews, button } = setupPanel();
    await within(panel).findByText('Child Fee');
    const input = screen.getByLabelText('Fee Rate');
    fireEvent.change(input, { target: { value: '5' } });
    await waitFor(() => expect(panel.textContent).toContain('5.0 sat/vB'));
    expect(previews).toEqual([0n, 5n]);
    expect(button().disabled).toBe(false);

    fireEvent.change(input, { target: { value: '0' } });
    expect(await within(panel).findByText('Type a fee rate of 1 sat/vB or more.')).toBeTruthy();
    expect(within(panel).queryByText('Child Fee')).toBeNull();
    expect(button().disabled).toBe(true);
    expect(previews).toEqual([0n, 5n]);
  });

  it('takes the rate of an estimate, rounded up', async () => {
    const { panel, previews } = setupPanel();
    await within(panel).findByText('Child Fee');
    await waitFor(() => expect(within(panel).getAllByText('8 sat/vB')).toHaveLength(3));
    fireEvent.click(within(panel).getByRole('button', { name: /^Medium/ }));
    await waitFor(() => expect((screen.getByLabelText('Fee Rate') as HTMLInputElement).value).toBe('8'));
    await waitFor(() => expect(previews).toEqual([0n, 8n]));
  });

  it('says when the backend has no estimate', async () => {
    const { panel } = setupPanel({ estimate: 0 });
    await within(panel).findByText('Child Fee');
    await waitFor(() => expect(within(panel).getAllByText('-')).toHaveLength(3));
    fireEvent.click(within(panel).getByRole('button', { name: /^Slow/ }));
    expect(await within(panel).findByText('No fee estimate for 6 blocks. Type a rate instead.')).toBeTruthy();
  });

  it('shows the reason when no child reaches the rate', async () => {
    const { panel, button } = setupPanel({ preview: () => plan(2n, { reason: 'the output cannot pay the child fee' }) });
    expect(await within(panel).findByText('The output cannot pay the child fee.')).toBeTruthy();
    expect(within(panel).queryByText('Child Fee')).toBeNull();
    expect(button().disabled).toBe(true);
  });

  it('shows a failed first preview', async () => {
    const { panel, button } = setupPanel({
      preview: () => {
        throw new ConnectError('this wallet owns no unconfirmed output', Code.FailedPrecondition);
      },
    });
    expect(await within(panel).findByText('This wallet owns no unconfirmed output')).toBeTruthy();
    expect(within(panel).queryByLabelText('Fee Rate')).toBeNull();
    expect(button().disabled).toBe(true);
  });

  it('shows a failed child, then reports the child txid', async () => {
    const { panel, creates, onAccelerated, button } = setupPanel();
    await within(panel).findByText('Child Fee');
    fireEvent.click(button());
    expect(await within(panel).findByText('Insufficient funds')).toBeTruthy();
    expect(onAccelerated).not.toHaveBeenCalled();

    fireEvent.click(button());
    await waitFor(() => expect(onAccelerated).toHaveBeenCalledWith(child));
    expect(creates).toEqual([
      { vout: 1, rate: 2n },
      { vout: 1, rate: 2n },
    ]);
  });
});

type BumpPreview = Omit<MessageInitShape<typeof PreviewBumpFeeResponseSchema>, '$typeName'>;

function setupOverview(entries: ReturnType<typeof incoming>[], watchOnly = false, bump: BumpPreview = {}) {
  const creates: string[] = [];
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      getWalletStatus: () => ({ activeWalletId: 'w' }),
      getBalance: () => ({}),
      listTransactions: () => ({ transactions: entries }),
      listWallets: () => ({ wallets: [{ id: 'w', watchOnly }], activeWalletId: 'w' }),
      listUnspent: () => ({ utxos: [] }),
      getSidechainDepositTotals: () => ({}),
      estimateFee: () => ({ satPerVbyte: 3 }),
      previewCpfp: () => plan(2n),
      previewBumpFee: () => ({ suggestedFeeRate: 2n, ...bump }),
      createCpfp: (req) => {
        creates.push(req.parentTxid);
        return { childTxid: child };
      },
    });
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'mainnet' }) });
    service(BitwindowdService, notesAndBook());
  });
  render(
    <RpcProvider transport={transport} bitwindowdTransport={transport}>
      <L1Overview />
    </RpcProvider>,
  );
  return { creates };
}

const panel = (name: string) => screen.getByRole('region', { name });

describe('L1Overview CPFP', () => {
  const send = create(TransactionEntrySchema, { txid: parent, category: 'send', address: 'out', amountSats: -5n, fee: -0.00001, time: 100n });

  it('opens CPFP from the receipt menu and goes back to the receipt after it', async () => {
    const { creates } = setupOverview([incoming()]);
    fireEvent.click(await screen.findByRole('button', { name: /^Received/ }));
    await screen.findByRole('heading', { name: /^Received/ });
    fireEvent.click(screen.getByRole('button', { name: 'More actions' }));
    fireEvent.click(await screen.findByRole('menuitem', { name: 'Accelerate (CPFP)' }));
    const cpfp = panel('Accelerate (CPFP)');
    await within(cpfp).findByText('Child Fee');
    fireEvent.click(within(cpfp).getByRole('button', { name: 'Accelerate' }));
    await waitFor(() => expect(creates).toEqual([parent]));
    expect(await screen.findByRole('heading', { name: /^Received/ })).toBeTruthy();
    expect(screen.queryByRole('region', { name: 'Accelerate (CPFP)' })).toBeNull();
  });

  it('offers no CPFP for a confirmed payment or a watch-only wallet', async () => {
    setupOverview([incoming({ confirmations: 2 })]);
    fireEvent.click(await screen.findByRole('button', { name: /^Received/ }));
    fireEvent.click(await screen.findByRole('button', { name: 'More actions' }));
    expect(await screen.findByRole('menuitem', { name: 'Copy TXID' })).toBeTruthy();
    expect(screen.queryByRole('menuitem', { name: 'Accelerate (CPFP)' })).toBeNull();
    expect(screen.queryByRole('button', { name: 'Bump Fee' })).toBeNull();
    cleanup();

    setupOverview([incoming()], true);
    fireEvent.click(await screen.findByRole('button', { name: /^Received/ }));
    await screen.findByRole('heading', { name: /^Received/ });
    await waitFor(() => expect(screen.queryByRole('button', { name: 'Bump Fee' })).toBeNull());
    fireEvent.click(screen.getByRole('button', { name: 'More actions' }));
    expect(screen.queryByRole('menuitem', { name: 'Accelerate (CPFP)' })).toBeNull();
  });

  it('hands a send that cannot be replaced to CPFP', async () => {
    setupOverview([send], false, { reason: 'the wallet cannot sign every input', outputs: [{ isMine: true }] });
    fireEvent.click(await screen.findByRole('button', { name: /^Sent/ }));
    fireEvent.click(await screen.findByRole('button', { name: 'Bump Fee' }));
    const bump = panel('Bump the Fee');
    expect(await within(bump).findByText('The wallet cannot sign every input. We suggest CPFP instead.')).toBeTruthy();
    fireEvent.click(within(bump).getByRole('button', { name: 'Accelerate (CPFP)' }));
    expect(panel('Accelerate (CPFP)')).toBeTruthy();
    fireEvent.click(within(panel('Accelerate (CPFP)')).getByRole('button', { name: 'Back' }));
    expect(panel('Bump the Fee')).toBeTruthy();
  });

  it('puts CPFP in the panel menu when a send can also be replaced', async () => {
    setupOverview([send], false, { reason: 'no change output', canReplace: true, outputs: [{ isMine: true }] });
    fireEvent.click(await screen.findByRole('button', { name: /^Sent/ }));
    fireEvent.click(await screen.findByRole('button', { name: 'Bump Fee' }));
    const bump = panel('Bump the Fee');
    await within(bump).findByText('No change output. We suggest CPFP instead.');
    expect(within(bump).getByRole('button', { name: 'Replace Transaction' })).toBeTruthy();
    fireEvent.click(within(bump).getByRole('button', { name: 'More actions' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Accelerate (CPFP)' }));
    expect(panel('Accelerate (CPFP)')).toBeTruthy();
  });
});
