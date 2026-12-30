import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { MaturingDepositCard } from '@/components/maturing-deposit';

afterEach(cleanup);

describe('MaturingDepositCard', () => {
  it('shows the title, the amount with the blocks and the time, and opens on a tap', () => {
    const onOpen = vi.fn();
    render(<MaturingDepositCard amount="1.0000,0000 ECX" blocks={3} blockSeconds={null} onOpen={onOpen} />);
    const card = screen.getByRole('button');
    expect(card.textContent).toBe('Deposit maturing1.0000,0000 ECX ready in 3 blocks (about 30 min)');
    expect(card.className).toContain('bg-surface');
    expect(card.className).toContain('rounded-[20px]');
    fireEvent.click(card);
    expect(onOpen).toHaveBeenCalledOnce();
  });
});
