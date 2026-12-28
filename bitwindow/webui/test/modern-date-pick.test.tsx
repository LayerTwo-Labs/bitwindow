import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { useDatePicker } from '@/components/modern/date-pick';

function Probe({ onChange }: { onChange: (day: string) => void }) {
  const { open, input } = useDatePicker({ label: 'From Date', value: '', max: '2026-12-28', onChange });
  return (
    <>
      <button type="button" onClick={open}>
        Pick
      </button>
      {input}
    </>
  );
}

afterEach(cleanup);

describe('useDatePicker', () => {
  it('opens the picker and gives the picked day', () => {
    const onChange = vi.fn();
    render(<Probe onChange={onChange} />);
    const input = screen.getByLabelText<HTMLInputElement>('From Date');
    const showPicker = vi.fn();
    Object.defineProperty(input, 'showPicker', { value: showPicker, configurable: true });
    fireEvent.click(screen.getByRole('button', { name: 'Pick' }));
    expect(showPicker).toHaveBeenCalled();
    fireEvent.change(input, { target: { value: '2026-12-18' } });
    expect(onChange).toHaveBeenCalledWith('2026-12-18');
  });
});
