import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { Choices, CountField, countText, MessageCard, plural, TradeConfirm } from '@/components/modern/trade';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ back: vi.fn(), push: vi.fn(), replace: vi.fn() }),
}));

afterEach(cleanup);

describe('countText', () => {
  it('keeps the digits in groups of three', () => {
    expect(countText('1200')).toBe('1,200');
    expect(countText('12a3,4567')).toBe('1,234,567');
    expect(countText('')).toBe('');
  });
});

describe('plural', () => {
  it('adds an s to every count but one', () => {
    expect(plural(1, 'market')).toBe('1 market');
    expect(plural(3, 'market')).toBe('3 markets');
  });
});

describe('CountField', () => {
  function Harness({ onMax }: { onMax?: () => void }) {
    const [value, setValue] = useState('');
    return <CountField value={value} onChange={setValue} unit="shares" detail="Balance 1 BTC" onMax={onMax} />;
  }

  it('groups the typed count and shows Max', () => {
    const onMax = vi.fn();
    render(<Harness onMax={onMax} />);
    const input = screen.getByRole('textbox', { name: 'Count' });
    fireEvent.change(input, { target: { value: '10000' } });
    expect(input).toHaveProperty('value', '10,000');
    screen.getByText('Balance 1 BTC');
    fireEvent.click(screen.getByRole('button', { name: 'Max' }));
    expect(onMax).toHaveBeenCalled();
  });

  it('sizes the input with a hidden copy of its text in the same grid cell', () => {
    render(<Harness />);
    const input = screen.getByRole('textbox', { name: 'Count' });
    const sizer = input.previousElementSibling;
    expect(sizer?.getAttribute('aria-hidden')).toBe('true');
    expect(sizer?.textContent).toBe('0');
    fireEvent.change(input, { target: { value: '500000' } });
    expect(sizer?.textContent).toBe('500,000');
    expect(input.className).toContain('col-start-1 row-start-1');
    expect(sizer?.className).toContain('col-start-1 row-start-1');
  });

  it('leaves out Max with no handler', () => {
    render(<Harness />);
    expect(screen.queryByRole('button', { name: 'Max' })).toBeNull();
  });
});

describe('Choices', () => {
  it('marks the selected box and picks another', () => {
    const onChange = vi.fn();
    render(
      <Choices
        choices={[
          { value: 1, label: 'Yes', detail: '62%' },
          { value: 0, label: 'No', detail: '38%' },
        ]}
        selected={1}
        onChange={onChange}
      />,
    );
    expect(screen.getByRole('button', { name: 'Yes 62%' }).getAttribute('aria-pressed')).toBe('true');
    fireEvent.click(screen.getByRole('button', { name: 'No 38%' }));
    expect(onChange).toHaveBeenCalledWith(0);
  });
});

describe('MessageCard', () => {
  it('shows an error with its way forward', () => {
    const onAction = vi.fn();
    render(<MessageCard text="Failed" error action="Try Again" onAction={onAction} />);
    screen.getByRole('alert');
    fireEvent.click(screen.getByRole('button', { name: 'Try Again' }));
    expect(onAction).toHaveBeenCalled();
  });
});

describe('TradeConfirm', () => {
  it('shows a failed run and keeps the step open', async () => {
    const run = vi.fn().mockRejectedValue(new Error('node is down'));
    render(<TradeConfirm title="Buy Yes" action="Buy" rows={[['Shares', '100']]} run={run} onBack={vi.fn()} />);
    screen.getByText('Check the trade before it goes to the chain.');
    screen.getByText('Shares');
    fireEvent.click(screen.getByRole('button', { name: 'Confirm Buy' }));
    await waitFor(() => screen.getByText('Node is down'));
    screen.getByRole('region', { name: 'Buy Yes' });
  });
});
