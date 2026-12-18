import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { PsbtSigner } from '@/components/psbt-signer';
import { walletPasswordHeader } from '@/components/wallet-password';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { bytesToBase64 } from '@/lib/psbt';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/psbt-signer',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

const unsignedBytes = new Uint8Array([0x70, 0x73, 0x62, 0x74, 0xff, 1, 2, 3]);
const unsigned = bytesToBase64(unsignedBytes);
const signed = bytesToBase64(new Uint8Array([0x70, 0x73, 0x62, 0x74, 0xff, 9, 9, 9]));
const txid = 'e'.repeat(64);

function setup({ refuseCombine = false } = {}) {
  const calls: string[] = [];
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      listWallets: () => ({ activeWalletId: 'w1', wallets: [{ id: 'w1', name: 'Main' }] }),
      decodeTransaction: (req) => {
        calls.push(`decode ${req.walletId} ${req.checkOwnership}`);
        return {
          isPsbt: true,
          inputs: [{}],
          outputs: [{ valueSats: 50_000_000n, address: 'bcrt1qpay' }],
          feeSats: 423n,
          hasFee: true,
          vsizeVbytes: 141,
          feeRateSatVb: 3,
          warningMessage: 'Input 0 is not yours',
        };
      },
      combinePsbt: (req, ctx) => {
        if (ctx.requestHeader.get(walletPasswordHeader) !== btoa('pass')) {
          throw new ConnectError('wrong wallet password', Code.PermissionDenied);
        }
        if (refuseCombine) {
          throw new ConnectError('different tx', Code.InvalidArgument);
        }
        calls.push(`combine ${req.psbtBase64.join(',')}`);
        return { psbtBase64: 'combined' };
      },
      finalizePsbt: () => ({ rawTxHex: 'beef' }),
      broadcastTransaction: (req) => {
        calls.push(`broadcast ${req.walletId} ${req.txHex}`);
        return { txid };
      },
    });
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
  });
  render(
    <RpcProvider transport={transport}>
      <PsbtSigner />
    </RpcProvider>,
  );
  return calls;
}

const sign = () => fireEvent.click(screen.getByRole('button', { name: 'Sign with external signer' }));

describe('PsbtSigner', () => {
  it('asks for a valid PSBT', async () => {
    setup();
    sign();
    expect(await screen.findByText('Paste an unsigned PSBT first')).toBeTruthy();
    fireEvent.change(screen.getByLabelText('base64 PSBT'), { target: { value: btoa('hello') } });
    sign();
    expect(await screen.findByText('Not a valid base64 PSBT')).toBeTruthy();
  });

  it('reviews the PSBT, shows the QR and broadcasts a pasted signed PSBT', async () => {
    const calls = setup();
    await waitFor(() => expect(calls).toEqual([]));
    fireEvent.change(screen.getByLabelText('base64 PSBT'), {
      target: { value: `${unsigned.slice(0, 4)}\n${unsigned.slice(4)}` },
    });
    expect(await screen.findByText('0.5000,0000 ECX to bcrt1qpay')).toBeTruthy();
    expect(screen.getByRole('alert').textContent).toBe('Input 0 is not yours');
    expect(screen.getByText('3.00 szat/vB')).toBeTruthy();
    expect(calls).toEqual(['decode w1 true']);

    sign();
    const dialog = await screen.findByRole('dialog', { name: 'External signer (airgap)' });
    expect(within(dialog).getByText('Show this unsigned PSBT to your signer')).toBeTruthy();
    expect(within(dialog).getByText('Single frame')).toBeTruthy();
    fireEvent.click(within(dialog).getByRole('button', { name: 'Next: import signed' }));

    fireEvent.click(within(dialog).getByRole('button', { name: 'Confirm signed' }));
    expect(await within(dialog).findByText('Provide the signed PSBT first')).toBeTruthy();
    fireEvent.change(within(dialog).getByLabelText('Or paste signed PSBT (base64)'), { target: { value: signed } });
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'nope' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Confirm signed' }));
    expect(await within(dialog).findByText('Failed to broadcast: wrong wallet password')).toBeTruthy();

    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'pass' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Confirm signed' }));
    expect(await screen.findByText(txid)).toBeTruthy();
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(calls.slice(1)).toEqual([`combine ${unsigned},${signed}`, 'broadcast w1 beef']);
    expect((screen.getByLabelText('base64 PSBT') as HTMLTextAreaElement).value).toBe('');
  });

  it('loads the signed PSBT from a file and names a PSBT of another transaction', async () => {
    setup({ refuseCombine: true });
    fireEvent.change(screen.getByLabelText('base64 PSBT'), { target: { value: unsigned } });
    await screen.findByText('0.5000,0000 ECX to bcrt1qpay');
    sign();
    const dialog = await screen.findByRole('dialog', { name: 'External signer (airgap)' });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Next: import signed' }));
    fireEvent.click(within(dialog).getByRole('button', { name: 'Signer menu' }));
    expect(screen.getAllByRole('menuitem').map((m) => m.textContent)).toEqual(['Load from file']);
    fireEvent.keyDown(document.activeElement ?? document.body, { key: 'Escape' });

    const file = new File([unsignedBytes.slice(0, 5), new Uint8Array([9, 9, 9])], 'signed.psbt');
    fireEvent.change(within(dialog).getByLabelText('Signed PSBT file'), { target: { files: [file] } });
    await waitFor(() =>
      expect((within(dialog).getByLabelText('Or paste signed PSBT (base64)') as HTMLTextAreaElement).value).toBe(
        signed,
      ),
    );
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'pass' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Confirm signed' }));
    expect(await within(dialog).findByText('This PSBT is for another transaction')).toBeTruthy();

    fireEvent.click(within(dialog).getByRole('button', { name: 'Back' }));
    expect(within(dialog).getByText('Show this unsigned PSBT to your signer')).toBeTruthy();
  });
});
