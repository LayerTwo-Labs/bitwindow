import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { SendPanel } from '@/components/chain-transfer';
import type { ChainApi } from '@/lib/chain-api';
import { RpcProvider } from '@/lib/rpc';
import { bitcoin } from '@/lib/ticker';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/chain',
  useSearchParams: () => new URLSearchParams('name=truthcoin'),
}));

afterEach(cleanup);

const api = {
  newAddress: async () => 'tc1new',
  transfer: async () => 'f'.repeat(64),
  withdrawFee: { kind: 'rate', satPerByte: 1, reserveSats: 1000n },
} as unknown as ChainApi;

function renderPanel(available: bigint) {
  render(
    <RpcProvider transport={createRouterTransport(() => {})}>
      <SendPanel name="truthcoin" title="Truthcoin" api={api} available={available} ticker={bitcoin} onClose={() => {}} />
    </RpcProvider>,
  );
}

describe('SendPanel', () => {
  it('keeps the fee reserve out of Max', () => {
    renderPanel(5000n);
    fireEvent.click(screen.getByRole('button', { name: 'MAX' }));
    expect((screen.getByLabelText('Amount (BTC)') as HTMLInputElement).value).toBe('0.00004');
  });

  it('refuses an amount that leaves no fee', () => {
    renderPanel(5000n);
    fireEvent.change(screen.getByLabelText('Amount (BTC)'), { target: { value: '0.00005' } });
    expect(screen.getByText('The amount and the network fee are more than the Truthcoin balance.')).toBeTruthy();
  });
});
