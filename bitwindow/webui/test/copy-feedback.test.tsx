import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { CopyAddress, CopyButton, CopyLink, CopyRow, copiedMs } from '@/components/modern/copy';

const writeText = vi.fn((_: string) => Promise.resolve());

beforeEach(() => {
  vi.useFakeTimers();
  writeText.mockClear();
  Object.defineProperty(window, 'isSecureContext', { value: true, configurable: true });
  Object.defineProperty(navigator, 'clipboard', { value: { writeText }, configurable: true });
});

afterEach(() => {
  cleanup();
  vi.useRealTimers();
});

async function tap(name: string) {
  await act(async () => {
    fireEvent.click(screen.getByRole('button', { name }));
  });
}

describe('copy feedback', () => {
  it('shows Copied with a check, then Copy again after copiedMs', async () => {
    const { container } = render(<CopyButton text="bc1qxy" />);
    expect(container.querySelector('svg')).toBeNull();
    await tap('Copy');
    expect(writeText).toHaveBeenCalledWith('bc1qxy');
    expect(screen.getByRole('button', { name: 'Copied' }).querySelector('svg')).toBeTruthy();
    act(() => vi.advanceTimersByTime(copiedMs - 1));
    expect(screen.getByRole('button', { name: 'Copied' })).toBeTruthy();
    act(() => vi.advanceTimersByTime(1));
    expect(screen.getByRole('button', { name: 'Copy' }).querySelector('svg')).toBeNull();
  });

  it('keeps the width of a link label while it shows Copied', async () => {
    render(<CopyLink text="00ff" label="Copy Hex" />);
    await tap('Copy Hex');
    const button = screen.getByRole('button', { name: 'Copied' });
    expect(button.querySelector('.invisible')?.textContent).toBe('Copy Hex');
    act(() => vi.advanceTimersByTime(copiedMs));
    expect(screen.getByRole('button', { name: 'Copy Hex' })).toBe(button);
  });

  it('swaps the copy icon of a row for a check', async () => {
    render(<CopyRow label="Hex" value="68" />);
    await tap('Copy Hex');
    expect(screen.getByRole('button', { name: 'Copied' })).toBeTruthy();
    act(() => vi.advanceTimersByTime(copiedMs));
    expect(screen.getByRole('button', { name: 'Copy Hex' })).toBeTruthy();
  });

  it('shows Copied in place of an address, then the address again', async () => {
    render(<CopyAddress address="bc1qxy" center />);
    expect(screen.queryByText('Copied')).toBeNull();
    await tap('Copy address');
    expect(writeText).toHaveBeenCalledWith('bc1qxy');
    expect(screen.getByText('Copied')).toBeTruthy();
    expect(screen.getByText('bc1qxy').closest('.invisible')).not.toBeNull();
    act(() => vi.advanceTimersByTime(copiedMs));
    expect(screen.queryByText('Copied')).toBeNull();
    expect(screen.getByText('bc1qxy').closest('.invisible')).toBeNull();
  });
});
