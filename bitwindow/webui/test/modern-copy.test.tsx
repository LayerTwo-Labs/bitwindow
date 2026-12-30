import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { CopyRow, Mono } from '@/components/modern/copy';

function clipboard(writeText: (text: string) => Promise<void>) {
  Object.defineProperty(window, 'isSecureContext', { value: true, configurable: true });
  Object.defineProperty(navigator, 'clipboard', { value: { writeText }, configurable: true });
}

afterEach(cleanup);

describe('CopyRow', () => {
  it('shows the short value and copies the full value', async () => {
    const writeText = vi.fn(() => Promise.resolve());
    clipboard(writeText);
    render(<CopyRow label="SHA256" value="abcdef0123" short="abc…123" />);
    expect(screen.getByText('abc…123')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Copy SHA256' }));
    await waitFor(() => expect(writeText).toHaveBeenCalledWith('abcdef0123'));
  });

  it('copies the full value on a tap of the row', async () => {
    const writeText = vi.fn(() => Promise.resolve());
    clipboard(writeText);
    render(<CopyRow label="Address" value="bcrt1qlongaddress" short="bcrt1q…ress" />);
    fireEvent.click(screen.getByText('Address'));
    await waitFor(() => expect(writeText).toHaveBeenCalledWith('bcrt1qlongaddress'));
  });

  it('runs onClick on a tap of the row', () => {
    const onClick = vi.fn();
    render(<CopyRow label="Hex" value="68656c6c6f" onClick={onClick} />);
    fireEvent.click(screen.getByText('68656c6c6f'));
    expect(onClick).toHaveBeenCalled();
  });

  it('shows a dash for an empty value', () => {
    render(<CopyRow label="Hex" value="" />);
    expect(screen.getByText('—')).toBeTruthy();
  });

  it('shows the copy error', async () => {
    clipboard(() => Promise.reject(new Error('denied')));
    render(<CopyRow label="Hex" value="68" />);
    fireEvent.click(screen.getByRole('button', { name: 'Copy Hex' }));
    expect((await screen.findByRole('alert')).textContent).toBe('Could not copy: denied');
  });
});

describe('Mono', () => {
  it('keeps the line breaks', () => {
    render(<Mono>{'a\nb'}</Mono>);
    expect(screen.getByText(/a\s+b/).tagName).toBe('PRE');
  });
});
