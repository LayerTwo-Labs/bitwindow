import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ReceivePanel, SendPanel, sendLimits } from '@/components/chain-transfer';
import type { WithdrawFee } from '@/lib/chain-api';
import { bitcoin } from '@/lib/ticker';
import { loadWalletCoreBeforeAll } from './wallet-core-wasm';

loadWalletCoreBeforeAll();

afterEach(cleanup);

const rate: WithdrawFee = { kind: 'rate', satPerByte: 1, reserveSats: 1000n };
const fixed: WithdrawFee = { kind: 'fixed', sats: 1000n };

function renderSend(fee: WithdrawFee, onSend = vi.fn(async () => 'f'.repeat(64))) {
  render(<SendPanel title="Truthcoin" available={5000n} fee={fee} ticker={bitcoin} onSend={onSend} onClose={() => {}} />);
  return onSend;
}

describe('sendLimits', () => {
  it('keeps the fixed fee and the reserve out of the most', () => {
    expect(sendLimits(5000n, fixed)).toEqual({ maxSats: 4000n, feeSats: 1000n });
    expect(sendLimits(5000n, rate)).toEqual({ maxSats: 4000n, feeSats: 0n });
    expect(sendLimits(500n, fixed)).toEqual({ maxSats: 0n, feeSats: 1000n });
  });
});

describe('SendPanel', () => {
  it('keeps the fee reserve out of Max', () => {
    renderSend(rate);
    fireEvent.click(screen.getByRole('button', { name: 'Max' }));
    expect((screen.getByLabelText('Amount') as HTMLInputElement).value).toBe('0.00004');
  });

  it('refuses an amount that leaves no fee', () => {
    renderSend(rate);
    fireEvent.change(screen.getByLabelText('Amount'), { target: { value: '0.00005' } });
    expect(screen.getByText('You can send 0.0000,4000 BTC at most.')).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Send' }) as HTMLButtonElement).disabled).toBe(true);
  });

  it('shows the balance after the fixed fee and the sent coins', async () => {
    const onSend = renderSend(fixed);
    fireEvent.change(screen.getByLabelText('Amount'), { target: { value: '0.00002' } });
    fireEvent.change(screen.getByLabelText('To'), { target: { value: 'tc1to' } });
    expect(screen.getByText('Balance After').nextSibling?.textContent).toBe('0.0000,2000 BTC');
    fireEvent.click(screen.getByRole('button', { name: 'Send' }));
    await waitFor(() => expect(screen.getByText('Sent 0.0000,2000 BTC to')).toBeTruthy());
    expect(onSend).toHaveBeenCalledWith('tc1to', 2000n);
  });

  it('shows why a send failed', async () => {
    renderSend(
      fixed,
      vi.fn(async () => {
        throw new Error('not enough funds');
      }),
    );
    fireEvent.change(screen.getByLabelText('Amount'), { target: { value: '0.00002' } });
    fireEvent.change(screen.getByLabelText('To'), { target: { value: 'tc1to' } });
    fireEvent.click(screen.getByRole('button', { name: 'Send' }));
    await waitFor(() => expect(screen.getByRole('alert').textContent).toBe('Not enough funds'));
  });
});

describe('SendPanel with maturing coins', () => {
  const renderMaturing = (onSend = vi.fn(async () => 'f'.repeat(64))) => {
    render(
      <SendPanel title="Thunder" available={0n} maturing={50_000n} fee={fixed} ticker={bitcoin} onSend={onSend} onClose={() => {}} />,
    );
    return onSend;
  };

  it('blocks a send of maturing coins before a broadcast and tells why', () => {
    const onSend = renderMaturing();
    fireEvent.change(screen.getByLabelText('Amount'), { target: { value: '0.0002' } });
    fireEvent.change(screen.getByLabelText('To'), { target: { value: 'tc1to' } });
    expect(screen.getByText('You can send 0.0000,0000 BTC at most. 0.0005,0000 BTC is still maturing.')).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Send' }) as HTMLButtonElement).disabled).toBe(true);
    expect(onSend).not.toHaveBeenCalled();
  });

  it('shows the maturing text in place of the node error', async () => {
    render(
      <SendPanel
        title="Thunder"
        available={5000n}
        fee={fixed}
        ticker={bitcoin}
        onSend={vi.fn(async () => {
          throw new Error('the node refused the transaction: node error: state error: immature deposit outpoint');
        })}
        onClose={() => {}}
      />,
    );
    fireEvent.change(screen.getByLabelText('Amount'), { target: { value: '0.00002' } });
    fireEvent.change(screen.getByLabelText('To'), { target: { value: 'tc1to' } });
    fireEvent.click(screen.getByRole('button', { name: 'Send' }));
    await waitFor(() =>
      expect(screen.getByRole('alert').textContent).toBe('Some coins are still maturing. Try again after the next block.'),
    );
  });
});

describe('ReceivePanel', () => {
  it('shows the address and asks for a new one', () => {
    const onNew = vi.fn();
    render(<ReceivePanel title="Thunder" address="tx1addr" error={null} loading={false} onNew={onNew} onClose={() => {}} />);
    expect(screen.getByRole('img', { name: 'QR code' })).toBeTruthy();
    expect(screen.getByText('Send only Thunder coins to this address.')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'New Address' }));
    expect(onNew).toHaveBeenCalled();
  });

  it('shows the error of the address', () => {
    render(<ReceivePanel title="Thunder" address={null} error="no node" loading={false} onNew={() => {}} onClose={() => {}} />);
    expect(screen.getByText('No node')).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Copy' }) as HTMLButtonElement).disabled).toBe(true);
  });
});
