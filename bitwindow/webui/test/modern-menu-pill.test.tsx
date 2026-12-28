import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { MenuPill } from '@/components/modern/menu-pill';

afterEach(cleanup);

describe('MenuPill', () => {
  it('opens its menu', () => {
    const pick = vi.fn();
    render(<MenuPill label="All Chains" items={[{ label: 'Thunder', onSelect: pick }]} onClear={null} />);
    fireEvent.click(screen.getByRole('button', { name: 'All Chains' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Thunder' }));
    expect(pick).toHaveBeenCalled();
  });

  it('clears the choice', () => {
    const clear = vi.fn();
    render(<MenuPill label="Thunder" items={[]} onClear={clear} />);
    fireEvent.click(screen.getByRole('button', { name: 'Clear Thunder' }));
    expect(clear).toHaveBeenCalled();
  });
});
