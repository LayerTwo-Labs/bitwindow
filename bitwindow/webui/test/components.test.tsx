import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { LoginForm } from '@/components/login-form';
import { TxTable, type TxRow } from '@/components/tx-table';
import { readToken } from '@/lib/token';

const replace = vi.fn();
vi.mock('next/navigation', () => ({ useRouter: () => ({ replace }), usePathname: () => '/' }));

afterEach(() => {
  cleanup();
  sessionStorage.clear();
  localStorage.clear();
  replace.mockReset();
});

describe('LoginForm', () => {
  it('stores a token that drivechaind takes and clears the field', async () => {
    const check = vi.fn().mockResolvedValue(null);
    render(<LoginForm check={check} />);
    const input = screen.getByLabelText('Login token') as HTMLInputElement;
    expect(input.type).toBe('password');
    fireEvent.change(input, { target: { value: ' secret-token ' } });
    fireEvent.click(screen.getByRole('button', { name: 'Sign in' }));
    await waitFor(() => expect(replace).toHaveBeenCalledWith('/'));
    expect(check).toHaveBeenCalledWith('secret-token');
    expect(readToken()).toBe('secret-token');
    expect(localStorage.length).toBe(0);
    expect(input.value).toBe('');
    expect(document.body.textContent).not.toContain('secret-token');
  });

  it('keeps a refused token out of storage', async () => {
    render(<LoginForm check={vi.fn().mockResolvedValue('drivechaind refused the token.')} />);
    fireEvent.change(screen.getByLabelText('Login token'), { target: { value: 'wrong' } });
    fireEvent.click(screen.getByRole('button', { name: 'Sign in' }));
    expect(await screen.findByText('drivechaind refused the token.')).toBeTruthy();
    expect(readToken()).toBeNull();
    expect(replace).not.toHaveBeenCalled();
  });

  it('asks for a token before a call', async () => {
    const check = vi.fn();
    render(<LoginForm check={check} />);
    fireEvent.click(screen.getByRole('button', { name: 'Sign in' }));
    expect(await screen.findByText('Paste the token first.')).toBeTruthy();
    expect(check).not.toHaveBeenCalled();
  });
});

const rows: TxRow[] = [
  {
    txid: 'aaaa1111',
    title: 'Sent',
    tone: 'warning',
    status: 'Unconfirmed',
    statusDetail: '0 confirmations',
    address: 'bcrt1qfirst',
    addressText: 'bcrt1qfirst',
    time: new Date(),
    netSats: -50_000n,
  },
  {
    txid: 'bbbb2222',
    title: 'Received',
    tone: 'success',
    status: 'Confirmed',
    statusDetail: '1 confirmation',
    address: 'bcrt1qsecond',
    addressText: 'bcrt1qsecond',
    time: new Date(),
    netSats: 70_000n,
  },
];

describe('TxTable', () => {
  it('filters by search and selects a row', () => {
    const onSelect = vi.fn();
    render(<TxTable rows={rows} unit="ECX" loading={false} error={null} selected={null} onSelect={onSelect} csvName="x.csv" />);
    expect(screen.getByText('Sent')).toBeTruthy();
    expect(screen.getByText('Received')).toBeTruthy();
    fireEvent.change(screen.getByPlaceholderText(/search/i), { target: { value: 'second' } });
    expect(screen.queryByText('Sent')).toBeNull();
    fireEvent.click(screen.getByText('Received'));
    expect(onSelect).toHaveBeenCalledWith('bbbb2222');
  });

  it('shows the error inline', () => {
    render(<TxTable rows={[]} unit="ECX" loading={false} error="Could not load" selected={null} onSelect={() => {}} csvName="x.csv" />);
    expect(screen.getByText('Could not load')).toBeTruthy();
  });
});

describe('copyText', () => {
  it('copies through a hidden field without the Clipboard API', async () => {
    const { copyText } = await import('@/components/ui');
    Object.defineProperty(window, 'isSecureContext', { value: false, configurable: true });
    let copied = '';
    document.execCommand = vi.fn(() => {
      copied = document.querySelector('textarea')?.value ?? '';
      return true;
    });
    await copyText('bcrt1qaddress');
    expect(document.execCommand).toHaveBeenCalledWith('copy');
    expect(copied).toBe('bcrt1qaddress');
    expect(document.querySelector('textarea')).toBeNull();
  });

  it('fails when the browser refuses the copy', async () => {
    const { copyText } = await import('@/components/ui');
    Object.defineProperty(window, 'isSecureContext', { value: false, configurable: true });
    document.execCommand = vi.fn(() => false);
    await expect(copyText('x')).rejects.toThrow('The browser refused to copy.');
  });
});
