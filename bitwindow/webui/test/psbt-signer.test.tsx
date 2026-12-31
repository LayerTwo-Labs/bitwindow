import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { PsbtSignerPanel } from '@/components/psbt-signer';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { bytesToBase64 } from '@/lib/psbt';
import { RpcProvider } from '@/lib/rpc';
import { loadWalletCoreBeforeAll } from './wallet-core-wasm';

loadWalletCoreBeforeAll();

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/psbt-signer',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

const unsignedBytes = new Uint8Array([0x70, 0x73, 0x62, 0x74, 0xff, 1, 2, 3]);
const unsigned = bytesToBase64(unsignedBytes);
const signed = bytesToBase64(new Uint8Array([0x70, 0x73, 0x62, 0x74, 0xff, 9, 9, 9]));
const txid = 'e'.repeat(64);

function setup({ refuseCombine = false, failFirst = false } = {}) {
  let fail = failFirst;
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
      combinePsbt: (req) => {
        if (fail) {
          fail = false;
          throw new ConnectError('wallet is locked', Code.FailedPrecondition);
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
      <PsbtSignerPanel onClose={() => {}} />
    </RpcProvider>,
  );
  return calls;
}

const sign = () => fireEvent.click(screen.getByRole('button', { name: 'Sign with External Signer' }));
const psbtField = () => screen.getByLabelText<HTMLTextAreaElement>('PSBT');
const signedField = (panel: HTMLElement) => within(panel).getByLabelText<HTMLTextAreaElement>('Or Paste Signed PSBT (Base64)');

describe('PsbtSigner', () => {
  it('asks for a valid PSBT', async () => {
    setup();
    sign();
    expect(await screen.findByText('Paste an unsigned PSBT first')).toBeTruthy();
    fireEvent.change(psbtField(), { target: { value: btoa('hello') } });
    sign();
    expect(await screen.findByText('Not a valid base64 PSBT')).toBeTruthy();
  });

  it('reviews the PSBT, shows the QR and broadcasts a pasted signed PSBT', async () => {
    const calls = setup({ failFirst: true });
    await waitFor(() => expect(calls).toEqual([]));
    fireEvent.change(psbtField(), {
      target: { value: `${unsigned.slice(0, 4)}\n${unsigned.slice(4)}` },
    });
    const home = screen.getByRole('region', { name: 'PSBT Signer' });
    expect(await within(home).findByText('0.5000,0000 ECX')).toBeTruthy();
    expect(within(home).getByText('0 of 1 inputs signed')).toBeTruthy();
    expect(within(home).getByText('bcrt1qpay')).toBeTruthy();
    expect(within(home).getByRole('alert').textContent).toBe('Input 0 is not yours');
    expect(within(home).getByText('3.00 szat/vB')).toBeTruthy();
    expect(calls).toEqual(['decode w1 true']);

    sign();
    const exported = await screen.findByRole('region', { name: 'External Signer (Airgap)' });
    expect(within(exported).getByText('Show this unsigned PSBT to your signer')).toBeTruthy();
    expect(within(exported).getByText('Single frame')).toBeTruthy();
    const qr = within(exported).getByRole('img', { name: 'qr code' });
    expect(qr.getAttribute('viewBox')).toMatch(/^0 0 (\d+) \1$/);
    expect(qr.querySelector('path')?.getAttribute('d')).toMatch(/^M0 0h1v1h-1z/);
    fireEvent.click(within(exported).getByRole('button', { name: 'Next: Import Signed' }));

    const panel = screen.getByRole('region', { name: 'Import the Signed PSBT' });
    fireEvent.click(within(panel).getByRole('button', { name: 'Confirm Signed' }));
    expect(await within(panel).findByText('Provide the signed PSBT first')).toBeTruthy();
    fireEvent.change(signedField(panel), { target: { value: signed } });
    fireEvent.click(within(panel).getByRole('button', { name: 'Confirm Signed' }));
    expect(await within(panel).findByText('Failed to broadcast: wallet is locked')).toBeTruthy();

    fireEvent.click(within(panel).getByRole('button', { name: 'Confirm Signed' }));
    expect(await screen.findByTitle(txid)).toBeTruthy();
    expect(screen.getByText('Broadcast')).toBeTruthy();
    expect(screen.queryByRole('region', { name: 'Import the Signed PSBT' })).toBeNull();
    expect(calls.slice(1)).toEqual([`combine ${unsigned},${signed}`, 'broadcast w1 beef']);
    expect(psbtField().value).toBe('');
  });

  it('loads the signed PSBT from a file and names a PSBT of another transaction', async () => {
    setup({ refuseCombine: true });
    fireEvent.change(psbtField(), { target: { value: unsigned } });
    await screen.findByText('0.5000,0000 ECX');
    sign();
    const exported = await screen.findByRole('region', { name: 'External Signer (Airgap)' });
    fireEvent.click(within(exported).getByRole('button', { name: 'Next: Import Signed' }));
    const panel = screen.getByRole('region', { name: 'Import the Signed PSBT' });
    expect(within(panel).getByText('Load from File')).toBeTruthy();

    const file = new File([unsignedBytes.slice(0, 5), new Uint8Array([9, 9, 9])], 'signed.psbt');
    fireEvent.change(within(panel).getByLabelText('Signed PSBT file'), { target: { files: [file] } });
    await waitFor(() => expect(signedField(panel).value).toBe(signed));
    fireEvent.click(within(panel).getByRole('button', { name: 'Confirm Signed' }));
    expect(await within(panel).findByText('This PSBT is for another transaction')).toBeTruthy();

    fireEvent.click(within(panel).getByRole('button', { name: 'Back' }));
    expect(screen.getByText('Show this unsigned PSBT to your signer')).toBeTruthy();
  });
});
