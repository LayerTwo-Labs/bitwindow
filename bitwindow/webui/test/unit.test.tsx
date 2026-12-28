import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it } from 'vitest';
import { CoinAmountField, UnitSwitch } from '@/components/modern/unit';
import { ecash } from '@/lib/ticker';
import { amountInput, formatAmount, parseAmount, readUnit, storeUnit, unitKey } from '@/lib/unit';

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
