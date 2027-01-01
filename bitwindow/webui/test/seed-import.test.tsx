import { createRouterTransport, type Interceptor } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, expect, it, vi } from 'vitest';
import { WalletBackupPage } from '@/components/wallet-backup';
import { MnemonicKind, NodeMode, WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';
import { importedSeed } from '@/lib/wallet-setup';

const { push } = vi.hoisted(() => ({ push: vi.fn() }));
vi.mock('@/lib/navigation', async (original) => ({
  ...(await original<typeof import('@/lib/navigation')>()),
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn() }),
}));

const phrase = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

afterEach(cleanup);

function setup() {
  const made: { imported: boolean; headers: string[] }[] = [];
  const record: Interceptor = (next) => (req) => {
    if (req.method.name === 'GenerateWallet') {
      made.push({ imported: req.contextValues.get(importedSeed), headers: [...req.header.keys()].filter((h) => h.startsWith('bw-')) });
    }
    return next(req);
  };
  const transport = createRouterTransport(
    ({ service }) => {
      service(WalletManagerService, {
        previewWalletFromEntropy: () => ({ entropyHex: '00'.repeat(16), mnemonic: phrase }),
        validateMnemonic: () => ({ kind: MnemonicKind.BIP39 }),
        getWalletStatus: () => ({ state: WalletState.UNLOCKED }),
        getNodeMode: () => ({ mode: NodeMode.FULL }),
        listWallets: () => ({ wallets: [] }),
        generateWallet: () => ({ walletId: 'a' }),
      });
    },
    { transport: { interceptors: [record] } },
  );
  return { made, transport };
}

const press = (name: string) => fireEvent.click(screen.getByRole('button', { name }));

it('marks a pasted seed as imported', async () => {
  const { made, transport } = setup();
  render(
    <RpcProvider transport={transport}>
      <WalletBackupPage mode="import" />
    </RpcProvider>,
  );
  fireEvent.change(screen.getByLabelText('Word 1'), { target: { value: phrase } });
  await screen.findByText('Valid checksum');
  press('Create Wallet');
  await waitFor(() => expect(made).toEqual([{ imported: true, headers: [] }]));
});

it('does not mark a new seed as imported', async () => {
  const { made, transport } = setup();
  render(
    <RpcProvider transport={transport}>
      <WalletBackupPage mode="generate" />
    </RpcProvider>,
  );
  await waitFor(() => expect(screen.queryAllByTestId('mnemonic-word')).toHaveLength(12));
  press('Re-enter Words');
  fireEvent.change(screen.getByLabelText('Word 1'), { target: { value: phrase } });
  press('Create Wallet');
  await waitFor(() => expect(made).toEqual([{ imported: false, headers: [] }]));
});
