import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { CoinAmount, CoinAmountField, UnitSwitch, unitInput } from '@/components/modern/unit';
import { RpcProvider } from '@/lib/rpc';
import { ecash } from '@/lib/ticker';
import { amountInput, formatAmount, moneyOf, parseAmount, readUnit, storeUnit, unitKey, useMoneyOf } from '@/lib/unit';

vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ push: vi.fn(), replace: vi.fn() }) }));

afterEach(() => {
  cleanup();
  window.localStorage.removeItem(unitKey);
});

describe('unit', () => {
  it('formats and parses an amount in each unit', () => {
    expect(formatAmount(150_000_000n, 'coin', ecash)).toBe('1.5000,0000 ECX');
    expect(formatAmount(150_000_000n, 'subunit', ecash)).toBe('150 000 000 szats');
    expect(parseAmount('1.5', 'coin')).toBe(150_000_000n);
    expect(parseAmount('1500', 'subunit')).toBe(1500n);
    expect(parseAmount('1.5', 'subunit')).toBeNull();
    expect(amountInput(1500n, 'coin')).toBe('0.000015');
    expect(amountInput(1500n, 'subunit')).toBe('1500');
  });

  it('writes money in the unit of the app, and in a fixed unit by name', () => {
    const coin = moneyOf('coin', ecash);
    expect(coin.coin(-25_000_000n)).toBe('-0.2500,0000 ECX');
    expect(coin.bare(12_345n)).toBe('0.0001,2345');
    expect(coin.signed(1n)).toBe('+0.0000,0001');
    expect(coin.signed(0n)).toBe('0.0000,0000');
    expect(coin.other(1_234n)).toBe('1 234 szats');
    const sub = moneyOf('subunit', ecash);
    expect(sub.symbol).toBe('szats');
    expect(sub.coin(150_000_000n)).toBe('150 000 000 szats');
    expect(sub.signed(-1234)).toBe('-1 234');
    expect(sub.other(150_000_000n)).toBe('1.5000,0000 ECX');
    expect(sub.fixedCoin(150_000_000n)).toBe('1.5000,0000 ECX');
    expect(coin.subunits(1500n)).toBe('1 500 szats');
  });

  it('shows coin text in the unit and gives back coin text', () => {
    const typed: string[] = [];
    const sub = unitInput(moneyOf('subunit', ecash), '0.000015', (v) => typed.push(v));
    expect(sub.value).toBe('1500');
    expect(sub.symbol).toBe('szats');
    expect(sub.inputMode).toBe('numeric');
    sub.onChange('2500');
    sub.onChange('1.5');
    expect(typed).toEqual(['0.000025']);
    const coin = unitInput(moneyOf('coin', ecash), '0.000015', (v) => typed.push(v));
    expect(coin.value).toBe('0.000015');
    coin.onChange('0.25');
    expect(typed).toEqual(['0.000025', '0.25']);
  });

  it('keeps the coin when nothing is saved', () => {
    expect(readUnit()).toBe('coin');
  });
});

function Form() {
  const [value, setValue] = useState('0.000015');
  return (
    <>
      <CoinAmountField value={value} onChange={setValue} ticker={ecash} />
      <output>{value}</output>
    </>
  );
}

describe('UnitSwitch', () => {
  it('saves the other unit on a click', () => {
    render(<UnitSwitch text="0 szats" />);
    fireEvent.click(screen.getByRole('button', { name: '0 szats, switch the unit' }));
    expect(window.localStorage.getItem(unitKey)).toBe('subunit');
  });
});

describe('CoinAmountField', () => {
  it('shows the other unit with the switch, and keeps the amount when the unit changes', () => {
    render(<Form />);
    const input = screen.getByLabelText('Amount') as HTMLInputElement;
    expect(input.value).toBe('0.000015');
    fireEvent.click(screen.getByRole('button', { name: '1 500 szats, switch the unit' }));
    expect(input.value).toBe('1500');
    expect(screen.getByText('szats')).toBeTruthy();
    expect(screen.getByRole('button', { name: '0.0000,1500 ECX, switch the unit' })).toBeTruthy();
    fireEvent.change(input, { target: { value: '2500' } });
    expect(screen.getByRole('status').textContent).toBe('0.000025');
  });

  it('takes no decimals in the subunit', () => {
    storeUnit('subunit');
    render(<Form />);
    const input = screen.getByLabelText('Amount') as HTMLInputElement;
    fireEvent.change(input, { target: { value: '1.5' } });
    expect(input.value).toBe('1500');
  });
});

function Written({ sats }: { sats: bigint }) {
  return <p>{useMoneyOf(ecash).coin(sats)}</p>;
}

describe('CoinAmount', () => {
  it('follows a switch of the unit', () => {
    render(
      <RpcProvider transport={createRouterTransport(() => {})}>
        <CoinAmount sats={-1500n} signed />
        <Written sats={1500n} />
        <UnitSwitch text="switch" />
      </RpcProvider>,
    );
    expect(screen.getByText('-0.0000,1500')).toBeTruthy();
    expect(screen.getByText('ECX')).toBeTruthy();
    expect(screen.getByText('0.0000,1500 ECX')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'switch, switch the unit' }));
    expect(screen.getByText('-1 500')).toBeTruthy();
    expect(screen.getByText('szats')).toBeTruthy();
    expect(screen.getByText('1 500 szats')).toBeTruthy();
  });
});
