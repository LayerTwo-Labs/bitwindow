import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { CopyRow } from '@/components/modern/copy';

const writeText = vi.fn(async (_text: string) => {});
Object.defineProperty(navigator, 'clipboard', { value: { writeText }, configurable: true });
Object.defineProperty(window, 'isSecureContext', { value: true, configurable: true });

afterEach(() => {
  cleanup();
  writeText.mockReset();
});

describe('CopyRow', () => {
  it('copies the full value from the row and from its button', () => {
    render(<CopyRow label="Address" value="bcrt1qlongaddress" short="bcrt1q…ress" />);
    expect(screen.getByText('bcrt1q…ress')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Copy Address' }));
    fireEvent.click(screen.getByText('Address'));
    expect(writeText.mock.calls).toEqual([['bcrt1qlongaddress'], ['bcrt1qlongaddress']]);
  });

  it('dims an empty value', () => {
    render(<CopyRow label="Code" value="" />);
    expect(screen.getByText('—')).toBeTruthy();
    expect((screen.getByText('Code').closest('button') as HTMLButtonElement).disabled).toBe(true);
  });

  it('shows why the copy failed', async () => {
    writeText.mockRejectedValueOnce(new Error('denied'));
    render(<CopyRow label="Address" value="bcrt1q" />);
    fireEvent.click(screen.getByRole('button', { name: 'Copy Address' }));
    expect(await screen.findByRole('alert')).toHaveProperty('textContent', 'Could not copy: denied');
  });
});
