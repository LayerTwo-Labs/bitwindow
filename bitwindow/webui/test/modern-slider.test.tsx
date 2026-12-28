import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { Slider } from '@/components/modern/slider';

afterEach(cleanup);

describe('Slider', () => {
  it('gives the chosen step', () => {
    const onChange = vi.fn();
    render(<Slider label="Coin Size Limit" value={4} max={9} onChange={onChange} />);
    const slider = screen.getByRole('slider', { name: 'Coin Size Limit' }) as HTMLInputElement;
    expect(slider.value).toBe('4');
    fireEvent.change(slider, { target: { value: '7' } });
    expect(onChange).toHaveBeenCalledWith(7);
  });

  it('takes no input with no handler', () => {
    render(<Slider label="Limit" value={0} max={3} onChange={null} />);
    expect(screen.getByRole('slider', { name: 'Limit' })).toHaveProperty('disabled', true);
  });
});
