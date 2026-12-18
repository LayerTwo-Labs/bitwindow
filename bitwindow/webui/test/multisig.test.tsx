import { create } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { Code, ConnectError, createClient, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { MultisigLoungePage } from '@/components/multisig-lounge';
import { encodeWalletPassword, walletPasswordHeader } from '@/components/wallet-password';
import { MiscService } from '@/gen/misc/v1/misc_pb';
import {
  MultisigGroupSchema,
  MultisigService,
  type MultisigTransaction,
  MultisigTransactionSchema,
  TxStatus,
  TxType,
} from '@/gen/multisig/v1/multisig_pb';
import { MultisigLoungeService } from '@/gen/multisiglounge/v1/multisiglounge_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { recordPsbt } from '@/lib/multisig-queries';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/multisig',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

const xA = `tpubA${'a'.repeat(100)}`;
const xB = `tpubB${'b'.repeat(100)}`;
const funding = 'f'.repeat(64);
const good = encodeWalletPassword('secret');

const group = create(MultisigGroupSchema, {
  id: 'abc123',
  name: 'Vault',
  m: 2,
  n: 2,
  keys: [
    { owner: 'MyKey0', xpub: xA, derivationPath: "m/84'/1'/8000'" },
    { owner: 'ExtKey1', xpub: xB, derivationPath: "m/84'/1'/0'" },
  ],
  txid: 'c'.repeat(64),
});

const draft = create(MultisigTransactionSchema, {
  id: 'D1A2B3C4',
  groupId: group.id,
  initialPsbt: 'P0',
  keyPsbts: [
    { keyId: xA, psbt: 'P0' },
    { keyId: xB, psbt: 'P0' },
  ],
  status: TxStatus.NEEDS_SIGNATURES,
  type: TxType.WITHDRAWAL,
  destination: 'bcrt1qdest',
  amount: 0.25,
  fee: 0.00001,
  inputs: [{ txid: funding, vout: 0 }],
  created: timestampFromDate(new Date(2026, 11, 17, 9, 30)),
  requiredSignatures: 2,
});

function fakeDaemons({ missing = false } = {}) {
  const stored = new Map<string, MultisigTransaction>([[draft.id, draft]]);
  const calls: { method: string; header: string | null }[] = [];
  const gate = (method: string, header: string | null) => {
    calls.push({ method, header });
    if (header !== good) {
      throw new ConnectError('wrong wallet password', Code.PermissionDenied);
    }
  };
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      listWallets: () => ({ activeWalletId: 'w1', wallets: [{ id: 'w1', name: 'Main' }] }),
    });
    service(OrchestratorService, {
      getDatadirNetwork: () => ({ selectedId: 'regtest', selectedName: 'Regtest' }),
      coreRawCall: (req) => {
        const [psbt] = JSON.parse(req.paramsJson) as string[];
        expect(req.method).toBe('decodepsbt');
        return { resultJson: JSON.stringify({ tx: { txid: psbt === 'PX' ? 'other' : 'spend' } }) };
      },
    });
    service(MultisigLoungeService, {
      findWalletKeys: () => ({ walletKeyIndices: [0] }),
      getGroupBalance: () => {
        if (missing) {
          throw new ConnectError('the watch-only wallet of the group does not exist', Code.NotFound);
        }
        return {
          confirmedSats: 100_000_000n,
          pendingSats: 0n,
          utxoCount: 1,
          utxos: [{ txid: funding, vout: 0, amountSats: 100_000_000n, safe: true }],
        };
      },
      getGroupHistory: () => ({
        transactions: [{ txid: funding, amountSats: 100_000_000n, isDeposit: true, confirmations: 3, status: 'broadcasted', time: 1n }],
      }),
      signTransaction: (req, ctx) => {
        gate('signTransaction', ctx.requestHeader.get(walletPasswordHeader));
        expect(req.psbtBase64).toBe('P0');
        return { psbtBase64: 'P1', addedSignatures: 1, isComplete: false };
      },
      validatePsbt: (req) => ({ signedXpubs: req.psbtBase64 === 'P1' ? [xA] : [] }),
    });
    service(MultisigService, {
      listGroups: () => ({ groups: [group] }),
      listTransactions: () => ({ transactions: [...stored.values()] }),
      getTransaction: (req) => {
        const tx = stored.get(req.transactionId);
        if (!tx) {
          throw new ConnectError('not found', Code.NotFound);
        }
        return tx;
      },
      saveTransaction: (req, ctx) => {
        gate('saveTransaction', ctx.requestHeader.get(walletPasswordHeader));
        if (req.transaction) {
          stored.set(req.transaction.id, req.transaction);
        }
        return { transaction: req.transaction };
      },
      saveGroup: (req) => ({ group: req.group }),
    });
    service(MiscService, {});
  });
  return { transport, calls, stored };
}

function renderLounge({ missing = false } = {}) {
  const { transport, calls, stored } = fakeDaemons({ missing });
  render(
    <RpcProvider transport={transport} bitwindowdTransport={transport}>
      <MultisigLoungePage />
    </RpcProvider>,
  );
  return { calls, stored };
}

const table = (name: string) => screen.getByRole('table', { name });

describe('Multisig Lounge', () => {
  it('shows the group and merges the chain deposit without a write', async () => {
    const { calls } = renderLounge();
    const groups = table('Multisig Groups');
    await within(groups).findByText('Vault');
    expect(within(groups).getByText('ABC123')).toBeTruthy();
    expect(within(groups).getByText('1.0000,0000')).toBeTruthy();
    const txs = table('Multisig Transactions');
    expect(await within(txs).findByText('Deposit')).toBeTruthy();
    expect(within(txs).getByText('Needs Signatures')).toBeTruthy();
    const rows = within(txs).getAllByRole('row').slice(1);
    expect(within(rows[0]).getByText('D1A2B3C4')).toBeTruthy();
    expect(calls).toEqual([]);
  });

  it('signs with the wallet password after a wrong one', async () => {
    const { calls, stored } = renderLounge();
    const txs = table('Multisig Transactions');
    const row = (await within(txs).findByText('D1A2B3C4')).closest('[role="row"]') as HTMLElement;
    fireEvent.click(within(row).getByRole('button', { name: 'Row menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Sign' }));
    const dialog = await screen.findByRole('dialog', { name: 'Sign Transaction Preview' });
    expect(within(dialog).getByText('Ready to sign')).toBeTruthy();
    expect(within(dialog).getByText('Awaiting external signature')).toBeTruthy();

    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'wrong' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Sign Transaction' }));
    expect(await within(dialog).findByText(/wrong wallet password/)).toBeTruthy();

    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'secret' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Sign Transaction' }));
    expect(await screen.findByText('Transaction signed successfully (1/2 signatures)')).toBeTruthy();
    expect(calls.map((c) => c.method)).toEqual(['signTransaction', 'signTransaction', 'saveTransaction']);
    const saved = stored.get(draft.id);
    expect(saved?.status).toBe(TxStatus.AWAITING_SIGNED_PSBTS);
    expect(saved?.keyPsbts.map((k) => [k.psbt, k.isSigned])).toEqual([
      ['P1', true],
      ['P0', false],
    ]);
  });

  it('opens the group details with the Flutter lines', async () => {
    renderLounge();
    fireEvent.click(await within(table('Multisig Groups')).findByText('Vault'));
    const details = await screen.findByText('Details');
    const panel = details.closest('section') as HTMLElement;
    expect(within(panel).getByText('Keys Required')).toBeTruthy();
    expect(within(panel).getByText('TXID (If Broadcasted)')).toBeTruthy();
    expect(within(panel).getByRole('button', { name: 'Fund This Group' })).toBeTruthy();
  });

  it('shows a group with no watch wallet and keeps the page', async () => {
    renderLounge({ missing: true });
    expect(await screen.findByText(/Vault: the watch-only wallet of the group does not exist/)).toBeTruthy();
    expect(within(table('Multisig Groups')).getByText('Vault')).toBeTruthy();
  });

  it('refuses a PSBT of another transaction', async () => {
    const { transport, stored } = fakeDaemons();
    const clients = {
      store: createClient(MultisigService, transport),
      lounge: createClient(MultisigLoungeService, transport),
      orchestrator: createClient(OrchestratorService, transport),
    };
    const options = { headers: { [walletPasswordHeader]: good } };
    await expect(recordPsbt(clients, draft.id, 'PX', [group], options)).rejects.toThrow(
      'The PSBT spends another transaction than D1A2B3C4',
    );
    expect(stored.get(draft.id)).toBe(draft);
  });
});
