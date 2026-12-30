import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { Receipt, ReceiptHistory, receiptTime } from '@/components/modern/receipt';

afterEach(cleanup);

describe('receiptTime', () => {
  it('writes the day, the month and the time, with the year of another year', () => {
    const now = new Date(2026, 11, 28, 9, 0);
    expect(receiptTime(new Date(2026, 11, 22, 18, 42), now)).toBe('22 December 18:42');
    expect(receiptTime(new Date(2025, 0, 3, 7, 5), now)).toBe('3 January 2025 07:05');
  });
});

describe('ReceiptHistory', () => {
  it('lists the steps with a bar for the progress', () => {
    render(
      <ReceiptHistory
        steps={[
          { title: 'Created', detail: 'Today', state: 'done' },
          { title: 'Miners vote', detail: '1 of 4', state: 'current', progress: 0.25 },
          { title: 'Paid out', detail: '', state: 'next' },
        ]}
      />,
    );
    const items = within(screen.getByRole('list', { name: 'History' })).getAllByRole('listitem');
    expect(items.map((i) => i.textContent)).toEqual(['CreatedToday', 'Miners vote1 of 4', 'Paid out']);
    expect((items[1].querySelector('[style]') as HTMLElement).style.width).toBe('25%');
  });

  it('draws a waiting step as an open circle with an hourglass, and its title in the main colour', () => {
    render(
      <ReceiptHistory
        steps={[
          { title: 'Confirmed', detail: '4 blocks', state: 'done' },
          { title: 'Maturing', detail: '46 blocks left', state: 'waiting' },
        ]}
      />,
    );
    const items = within(screen.getByRole('list', { name: 'History' })).getAllByRole('listitem');
    const circle = items[1].querySelector('span') as HTMLElement;
    expect(circle.className).toContain('border-line');
    expect(circle.className).not.toContain('bg-canvas');
    expect(circle.querySelector('svg')).toBeTruthy();
    expect(screen.getByText('Maturing').className).not.toContain('text-ink-2');
  });
});

describe('Receipt', () => {
  it('shows the title, the address, the rows, the history, the note and the buttons', () => {
    const onClose = vi.fn();
    const writeText = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(window, 'isSecureContext', { value: true, configurable: true });
    Object.defineProperty(navigator, 'clipboard', { value: { writeText }, configurable: true });
    render(
      <Receipt
        onClose={onClose}
        icon="arrowUp"
        title="Sent 1 BTC to"
        address="bc1qxyz"
        rows={<span>Fee row</span>}
        steps={[{ title: 'Sent', detail: '', state: 'done' }]}
        note="A note"
        error="node is down"
        buttons={<button type="button">View in Explorer</button>}
      />,
    );
    expect(screen.getByRole('heading', { name: 'Sent 1 BTC to' })).toBeTruthy();
    expect(screen.getByText('Fee row')).toBeTruthy();
    expect(screen.getByRole('list', { name: 'History' })).toBeTruthy();
    expect(screen.getByText('A note')).toBeTruthy();
    expect(screen.getByRole('alert').textContent).toBe('Node is down');
    fireEvent.click(screen.getByRole('button', { name: 'Copy address' }));
    expect(writeText).toHaveBeenCalledWith('bc1qxyz');
    fireEvent.click(screen.getByRole('button', { name: 'Close' }));
    expect(onClose).toHaveBeenCalled();
    expect(screen.getByRole('button', { name: 'View in Explorer' })).toBeTruthy();
  });
});

describe('Receipt hero', () => {
  it('keeps the full circle when the history is taller than the panel', () => {
    const steps = Array.from({ length: 12 }, (_, i) => ({ title: `Step ${i}`, detail: '', state: 'done' as const }));
    render(<Receipt onClose={() => {}} icon="arrowUp" color="#5b21b6" accent={false} title="Deposit" steps={steps} />);
    const scroller = document.querySelector('[data-sheet-scroll]') as HTMLElement;
    expect(scroller.className.split(' ')).toContain('*:shrink-0');
    const circle = scroller.querySelector('.rounded-full') as HTMLElement;
    expect(circle.className.split(' ')).toEqual(expect.arrayContaining(['size-14', 'shrink-0']));
  });
});
