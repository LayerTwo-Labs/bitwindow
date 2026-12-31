import { create } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { Code, ConnectError, createClient, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { MultisigLoungePage } from '@/components/multisig-lounge';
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
import { notifications } from '@/lib/notifications';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/multisig',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

const xA = `tpubA${'a'.repeat(100)}`;
const xB = `tpubB${'b'.repeat(100)}`;
const funding = 'f'.repeat(64);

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
  const calls: { method: string }[] = [];
  // The first sign fails one time.
  const gate = (method: string) => {
    calls.push({ method });
    if (method === 'signTransaction' && calls.filter((c) => c.method === method).length === 1) {
      throw new ConnectError('wallet is locked', Code.FailedPrecondition);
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
      signTransaction: (req) => {
        gate('signTransaction');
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
      saveTransaction: (req) => {
        gate('saveTransaction');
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

const list = (name: string) => screen.findByRole('list', { name });
const region = (name: string) => screen.findByRole('region', { name });
const toasts = () => notifications.snapshot().toasts.map((t) => t.title);

describe('Multisig Lounge', () => {
  it('shows the group and merges the chain deposit without a write', async () => {
    const { calls } = renderLounge();
    expect(await within(await list('Groups')).findByText('Vault')).toBeTruthy();
    expect(within(await list('Groups')).getByText('2 of 2 · 1 UTXO')).toBeTruthy();
    expect(within(await list('Groups')).getByText('1.0000,0000')).toBeTruthy();
    const txs = await screen.findByRole('list', { name: 'Transactions' });
    const rows = within(txs).getAllByRole('listitem');
    expect(within(rows[0]).getByText('0 of 2 signatures')).toBeTruthy();
    expect(within(rows[1]).getByText(/^Deposit · /)).toBeTruthy();
    expect(calls).toEqual([]);
  });

  it('signs after a failed try', async () => {
    const { calls, stored } = renderLounge();
    fireEvent.click(await screen.findByText('0 of 2 signatures'));
    const panel = await region('Vault');
    fireEvent.click(within(panel).getByRole('button', { name: 'Sign' }));
    const sign = await region('Sign Transaction Preview');
    expect(within(sign).getByText('Wallet key · ready to sign')).toBeTruthy();
    expect(within(sign).getByText('Awaiting external signature')).toBeTruthy();

    fireEvent.click(within(sign).getByRole('button', { name: 'Sign Transaction' }));
    expect(await within(sign).findByText(/wallet is locked/)).toBeTruthy();

    fireEvent.click(within(sign).getByRole('button', { name: 'Sign Transaction' }));
    await waitFor(() => expect(toasts()).toContain('Transaction signed successfully (1/2 signatures)'));
    expect(calls.map((c) => c.method)).toEqual(['signTransaction', 'signTransaction', 'saveTransaction']);
    const saved = stored.get(draft.id);
    expect(saved?.status).toBe(TxStatus.AWAITING_SIGNED_PSBTS);
    expect(saved?.keyPsbts.map((k) => [k.psbt, k.isSigned])).toEqual([
      ['P1', true],
      ['P0', false],
    ]);
  });

  it('opens the group panel with its keys', async () => {
    renderLounge();
    fireEvent.click(await within(await list('Groups')).findByText('Vault'));
    const panel = await region('Vault');
    expect(within(panel).getByText('ABC123')).toBeTruthy();
    expect(within(panel).getByText('Wallet key')).toBeTruthy();
    expect(within(panel).getByText('External key')).toBeTruthy();
    expect(within(panel).getByRole('button', { name: 'Fund This Group' })).toBeTruthy();
    expect(within(panel).getByRole('button', { name: 'Create Transaction' })).toBeTruthy();
  });

  it('refuses a new group with a name that is used', async () => {
    renderLounge();
    await within(await list('Groups')).findByText('Vault');
    fireEvent.click(screen.getByRole('button', { name: 'New Group' }));
    const panel = await region('New Multisig Group');
    fireEvent.change(within(panel).getByLabelText('Multisig Group Name'), { target: { value: 'vault' } });
    fireEvent.click(within(panel).getByRole('button', { name: /Add Public Key/ }));
    expect(await within(panel).findByText('A multisig group with this name already exists')).toBeTruthy();
    expect(within(panel).getByRole('button', { name: 'Save Multisig Group' })).toHaveProperty('disabled', true);
  });

  it('shows a group with no watch wallet and keeps the page', async () => {
    renderLounge({ missing: true });
    expect(await screen.findByText(/Vault: the watch-only wallet of the group does not exist/)).toBeTruthy();
    expect(within(await list('Groups')).getByText('Vault')).toBeTruthy();
  });

  it('refuses a PSBT of another transaction', async () => {
    const { transport, stored } = fakeDaemons();
    const clients = {
      store: createClient(MultisigService, transport),
      lounge: createClient(MultisigLoungeService, transport),
      orchestrator: createClient(OrchestratorService, transport),
    };
    await expect(recordPsbt(clients, draft.id, 'PX', [group])).rejects.toThrow(
      'The PSBT spends another transaction than D1A2B3C4',
    );
    expect(stored.get(draft.id)).toBe(draft);
  });
});
