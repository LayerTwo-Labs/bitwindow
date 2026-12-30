import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { InfoRow } from '@/components/modern/info-row';

afterEach(cleanup);

describe('InfoRow', () => {
  it('shows the label and value, and opens the explanation on a tap', () => {
    const open = vi.fn();
    render(<InfoRow label="Best Share" value="4.10G" onClick={open} />);
    const row = screen.getByRole('button', { name: /Best Share/ });
    expect(row.textContent).toBe('Best Share4.10G');
    fireEvent.click(row);
    expect(open).toHaveBeenCalledOnce();
  });
});
