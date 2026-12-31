import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { TransactionPanel } from '@/components/transaction-panel';
import { DecodedForm, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

const recipient = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';

const transport = createRouterTransport(({ service }) => {
  service(WalletManagerService, {
    decodeTransaction: (req) => ({
      form: DecodedForm.TXID,
      txid: req.input,
      version: 2,
      outputs: [
        { index: 0, valueSats: 0n, scriptType: 'nulldata', scriptPubkeyHex: '6a0568656c6c6f' },
        { index: 1, valueSats: 5000n, address: recipient, scriptType: 'witness_v0_keyhash', isMine: true, isChange: true },
      ],
    }),
  });
});

describe('TransactionPanel outputs', () => {
  it('names each output by its address or its OP_RETURN text, with its owner and type', async () => {
    render(
      <RpcProvider transport={transport}>
        <TransactionPanel txid={'a'.repeat(64)} onClose={() => {}} />
      </RpcProvider>,
    );
    fireEvent.click(await screen.findByText('Outputs (2)'));
    expect(screen.getByText('OP_RETURN: hello')).toBeTruthy();
    expect(screen.getByText('tb1qw508…7kxpjzsx')).toBeTruthy();
    expect(screen.getByText('Your change · witness_v0_keyhash')).toBeTruthy();
    expect(screen.queryByText('Unknown')).toBeNull();
    fireEvent.click(screen.getByText('OP_RETURN: hello'));
    expect(screen.getByText('OP_RETURN')).toBeTruthy();
    expect(screen.getByText('hello')).toBeTruthy();
    expect(screen.getByText('nulldata')).toBeTruthy();
  });
});
