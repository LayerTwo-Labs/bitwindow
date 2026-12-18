import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { Code, ConnectError, createRouterTransport, type Transport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { Settings } from '@/components/settings';
import { walletPasswordHeader } from '@/components/wallet-password';
import { BinaryType, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { RestoreWalletBackupStepState, WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';
import { authInterceptor, wrongPasswordMessage } from '@/lib/transport';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ replace: vi.fn(), push: vi.fn() }),
  usePathname: () => '/settings',
  useSearchParams: () => new URLSearchParams('section=wallet'),
}));

afterEach(cleanup);

const walletPassword = 'pass';
const backupPassword = 'old-pass';

type Call = { method: string; header: string | null; password?: string; filename?: string; backupId?: string };

type Options = { encrypted?: boolean; valid?: boolean; encryptedBackup?: boolean };

const localBackups = [
  {
    backupId: 'b1',
    createdAt: timestampFromDate(new Date(2026, 11, 17, 9, 30)),
    encrypted: true,
    valid: true,
    latestKnownBalance: [
      { binary: BinaryType.BITCOIND, displayName: '', confirmedSats: 100_000_000n, pendingSats: 0n },
      { binary: BinaryType.THUNDER, displayName: '', confirmedSats: 5_000n, pendingSats: 1_000n },
    ],
  },
  { backupId: 'b2', sourceName: 'broken', valid: false, errorMessage: 'wallet.json is missing' },
];

function setup(o: Options = {}) {
  const calls: Call[] = [];
  const onUnauth = vi.fn();
  const interceptors = [authInterceptor(() => 'token', onUnauth)];
  const header = (ctx: { requestHeader: Headers }) => ctx.requestHeader.get(walletPasswordHeader);
  const gate = (ctx: { requestHeader: Headers }) => {
    if (o.encrypted === false) {
      throw new ConnectError('set a wallet password in BitWindow to do this from the web UI', Code.FailedPrecondition);
    }
    if (header(ctx) !== btoa(walletPassword)) {
      throw new ConnectError('wrong wallet password', Code.PermissionDenied);
    }
  };
  const drivechaind = createRouterTransport(
    ({ service }) => {
      service(WalletManagerService, {
        listWallets: () => ({ wallets: [{ id: 'w1', name: 'Main' }], activeWalletId: 'w1' }),
        getWalletStatus: () => ({ state: WalletState.UNLOCKED, encrypted: o.encrypted ?? true }),
        listWalletBackups: (_, ctx) => {
          calls.push({ method: 'listWalletBackups', header: header(ctx) });
          return { backups: localBackups };
        },
        async *restoreWalletBackupStream(req, ctx) {
          calls.push({ method: 'restoreWalletBackupStream', header: header(ctx), password: req.password, backupId: req.backupId });
          gate(ctx);
          yield {
            steps: [
              { stepId: 'validate', name: 'Validating backup' },
              { stepId: 'verify', name: 'Verifying password' },
              { stepId: 'restore', name: 'Restoring wallet files' },
            ],
          };
          yield { status: { stepId: 'validate', state: RestoreWalletBackupStepState.STARTED } };
          yield { status: { stepId: 'validate', state: RestoreWalletBackupStepState.COMPLETED } };
          yield { status: { stepId: 'verify', state: RestoreWalletBackupStepState.STARTED } };
          if (req.password !== backupPassword) {
            yield { status: { stepId: 'verify', state: RestoreWalletBackupStepState.FAILED, error: wrongPasswordMessage } };
            throw new ConnectError(wrongPasswordMessage, Code.Unauthenticated);
          }
          yield { status: { stepId: 'verify', state: RestoreWalletBackupStepState.COMPLETED } };
          yield { status: { stepId: 'restore', state: RestoreWalletBackupStepState.STARTED } };
          yield { status: { stepId: 'restore', state: RestoreWalletBackupStepState.COMPLETED } };
          yield { status: { complete: true, state: RestoreWalletBackupStepState.COMPLETED } };
        },
      });
      service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    },
    { transport: { interceptors } },
  );
  const bitwindowd = createRouterTransport(
    ({ service }) => {
      service(WalletService, {
        validateBackup: (req, ctx) => {
          calls.push({ method: 'validateBackup', header: header(ctx), filename: req.filename });
          gate(ctx);
          if (o.valid === false) {
            return { valid: false, errorMessage: 'open zip: not a valid zip file' };
          }
          return { valid: true, hasWallet: true, encrypted: o.encryptedBackup ?? true };
        },
        restoreBackup: (req, ctx) => {
          calls.push({ method: 'restoreBackup', header: header(ctx), password: req.password, filename: req.filename });
          gate(ctx);
          if ((o.encryptedBackup ?? true) && req.password !== backupPassword) {
            throw new ConnectError(wrongPasswordMessage, Code.Unauthenticated);
          }
          return {};
        },
      });
    },
    { transport: { interceptors } },
  );
  const view = render(
    <RpcProvider transport={drivechaind as Transport} bitwindowdTransport={bitwindowd as Transport}>
      <Settings />
    </RpcProvider>,
  );
  return { calls, onUnauth, view };
}

const of = (calls: Call[], method: string) => calls.filter((c) => c.method === method);

async function openRestore() {
  fireEvent.click(await screen.findByRole('button', { name: 'Restore' }));
  expect(screen.getByRole('heading', { name: 'Restore from backup' })).toBeTruthy();
}

async function pickFile(container: HTMLElement, name = 'bitwindow-backup.zip') {
  const input = container.querySelector('input[type=file]') as HTMLInputElement;
  expect(input.accept).toBe('.zip,.json');
  fireEvent.change(input, { target: { files: [new File([new Uint8Array([80, 75, 3, 4])], name)] } });
  expect(await screen.findByText(name)).toBeTruthy();
}

const restoreButton = () => screen.getByRole('button', { name: 'Restore selected backup' }) as HTMLButtonElement;

describe('Restore from backup', () => {
  it('adds the wallets of an encrypted file, and asks again after a wrong backup password', async () => {
    const { calls, onUnauth, view } = setup();
    await openRestore();
    expect(restoreButton().disabled).toBe(true);
    await pickFile(view.container);
    fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: walletPassword } });
    fireEvent.click(restoreButton());

    const dialog = await screen.findByRole('dialog', { name: 'Encrypted wallet backup' });
    expect(dialog.textContent).toContain('bitwindow-backup.zip');
    expect(screen.getByText('Validating backup file')).toBeTruthy();
    fireEvent.change(within(dialog).getByLabelText('Password'), { target: { value: 'nope' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Restore' }));
    const again = await screen.findByRole('dialog', { name: 'Encrypted wallet backup' });
    await waitFor(() => expect(again.textContent).toContain('Incorrect password. Please try again.'));
    fireEvent.change(within(again).getByLabelText('Password'), { target: { value: backupPassword } });
    fireEvent.click(within(again).getByRole('button', { name: 'Restore' }));

    expect(await screen.findByText('Restored the backup. Your other wallets stay.')).toBeTruthy();
    expect(screen.getByText('Adding the wallets of the backup')).toBeTruthy();
    expect(of(calls, 'validateBackup')).toEqual([
      { method: 'validateBackup', header: btoa(walletPassword), filename: 'bitwindow-backup.zip' },
    ]);
    expect(of(calls, 'restoreBackup').map((c) => [c.header, c.password])).toEqual([
      [btoa(walletPassword), 'nope'],
      [btoa(walletPassword), backupPassword],
    ]);
    expect(onUnauth).not.toHaveBeenCalled();
  });

  it('goes back to the form after a wrong wallet password, with no restore', async () => {
    const { calls, view } = setup();
    await openRestore();
    await pickFile(view.container);
    fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: 'wrong' } });
    fireEvent.click(restoreButton());
    expect(await screen.findByText('Incorrect password')).toBeTruthy();
    expect(screen.getByRole('heading', { name: 'Restore from backup' })).toBeTruthy();
    expect(of(calls, 'restoreBackup')).toEqual([]);
  });

  it('stops at a damaged file', async () => {
    const { calls, view } = setup({ valid: false });
    await openRestore();
    await pickFile(view.container);
    fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: walletPassword } });
    fireEvent.click(restoreButton());
    expect(await screen.findByText('Restore failed: open zip: not a valid zip file')).toBeTruthy();
    expect(of(calls, 'restoreBackup')).toEqual([]);
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('keeps the form when the backup password dialog closes', async () => {
    const { calls, view } = setup();
    await openRestore();
    await pickFile(view.container);
    fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: walletPassword } });
    fireEvent.click(restoreButton());
    const dialog = await screen.findByRole('dialog', { name: 'Encrypted wallet backup' });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Cancel' }));
    expect(await screen.findByRole('heading', { name: 'Restore from backup' })).toBeTruthy();
    expect(of(calls, 'restoreBackup')).toEqual([]);
  });

  it('adds the wallets of a file with no backup password', async () => {
    const { calls, view } = setup({ encryptedBackup: false });
    await openRestore();
    await pickFile(view.container, 'wallet.json');
    fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: walletPassword } });
    fireEvent.click(restoreButton());
    expect(await screen.findByText('Restored the backup. Your other wallets stay.')).toBeTruthy();
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(of(calls, 'restoreBackup')).toEqual([
      { method: 'restoreBackup', header: btoa(walletPassword), password: '', filename: 'wallet.json' },
    ]);
  });

  it('shows the refusal of the web gate on a wallet with no password', async () => {
    const { calls, view } = setup({ encrypted: false });
    await openRestore();
    expect(screen.queryByLabelText('Wallet password')).toBeNull();
    await pickFile(view.container);
    fireEvent.click(restoreButton());
    expect(
      await screen.findByText('Restore failed: set a wallet password in BitWindow to do this from the web UI'),
    ).toBeTruthy();
    expect(of(calls, 'restoreBackup')).toEqual([]);
  });

  it('restores a local backup with its password through the stream', async () => {
    const { calls, onUnauth } = setup();
    await openRestore();
    const local = await screen.findByRole('button', { name: /17 Dec 09:30/ });
    expect(local.textContent).toContain('Bitcoin Core');
    expect(local.textContent).toContain('Thunder');
    expect(local.textContent).toContain('pending');
    const broken = screen.getByRole('button', { name: /broken/ }) as HTMLButtonElement;
    expect(broken.disabled).toBe(true);
    expect(broken.textContent).toContain('wallet.json is missing');
    fireEvent.click(local);
    expect(local.getAttribute('aria-pressed')).toBe('true');
    fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: walletPassword } });
    fireEvent.click(restoreButton());

    const dialog = await screen.findByRole('dialog', { name: 'Encrypted wallet backup' });
    expect(dialog.textContent).toContain('17 Dec 09:30');
    fireEvent.change(within(dialog).getByLabelText('Password'), { target: { value: 'nope' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Restore' }));
    const again = await screen.findByRole('dialog', { name: 'Encrypted wallet backup' });
    await waitFor(() => expect(again.textContent).toContain('Incorrect password. Please try again.'));
    fireEvent.change(within(again).getByLabelText('Password'), { target: { value: backupPassword } });
    fireEvent.click(within(again).getByRole('button', { name: 'Restore' }));

    expect(await screen.findByText('Wallet restored successfully!')).toBeTruthy();
    expect(screen.getByText('Verifying password')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Close' })).toBeTruthy();
    expect(of(calls, 'restoreWalletBackupStream').map((c) => [c.header, c.password, c.backupId])).toEqual([
      [btoa(walletPassword), 'nope', 'b1'],
      [btoa(walletPassword), backupPassword, 'b1'],
    ]);
    expect(of(calls, 'listWalletBackups')[0].header).toBeNull();
    expect(onUnauth).not.toHaveBeenCalled();
  });
});
