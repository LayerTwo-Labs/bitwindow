import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { LoginForm } from '@/components/login-form';
import { TxTable, type TxRow } from '@/components/tx-table';
import { readSession } from '@/lib/token';

const replace = vi.fn();
vi.mock('next/navigation', () => ({ useRouter: () => ({ replace }), usePathname: () => '/' }));

afterEach(() => {
  cleanup();
  sessionStorage.clear();
  localStorage.clear();
  replace.mockReset();
});

describe('LoginForm', () => {
  it('stores only the two session tokens and clears the field', async () => {
    const session = { drivechaind: 'session-a', bitwindowd: 'session-b', bitwindowdUrl: 'http://localhost:30301' };
    const logIn = vi.fn().mockResolvedValue({ session });
    render(<LoginForm logIn={logIn} />);
    const input = screen.getByLabelText('Login token') as HTMLInputElement;
    expect(input.type).toBe('password');
    fireEvent.change(input, { target: { value: ' cookie-token ' } });
    fireEvent.click(screen.getByRole('button', { name: 'Sign in' }));
    await waitFor(() => expect(replace).toHaveBeenCalledWith('/'));
    expect(logIn).toHaveBeenCalledWith('cookie-token');
    expect(readSession()).toEqual(session);
    expect(JSON.stringify({ ...sessionStorage })).not.toContain('cookie-token');
    expect(localStorage.length).toBe(0);
    expect(input.value).toBe('');
    expect(document.body.textContent).not.toContain('cookie-token');
  });

  it('keeps a refused token out of storage', async () => {
    render(<LoginForm logIn={vi.fn().mockResolvedValue({ error: 'drivechaind refused the token.' })} />);
    fireEvent.change(screen.getByLabelText('Login token'), { target: { value: 'wrong' } });
    fireEvent.click(screen.getByRole('button', { name: 'Sign in' }));
    expect(await screen.findByText('drivechaind refused the token.')).toBeTruthy();
    expect(readSession()).toBeNull();
    expect(sessionStorage.length).toBe(0);
    expect(replace).not.toHaveBeenCalled();
  });

  it('asks for a token before a call', async () => {
    const logIn = vi.fn();
    render(<LoginForm logIn={logIn} />);
    fireEvent.click(screen.getByRole('button', { name: 'Sign in' }));
    expect(await screen.findByText('Paste the token first.')).toBeTruthy();
    expect(logIn).not.toHaveBeenCalled();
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

  it('shows only the date, the status and the amount on a phone', () => {
    const matchMedia = window.matchMedia;
    window.matchMedia = ((query: string) => ({
      matches: true,
      media: query,
      addEventListener: () => {},
      removeEventListener: () => {},
    })) as unknown as typeof window.matchMedia;
    try {
      render(<TxTable rows={rows} unit="ECX" loading={false} error={null} selected={null} onSelect={() => {}} csvName="x.csv" />);
      const header = screen.getAllByRole('row')[0];
      expect([...header.children].map((c) => c.textContent)).toEqual(['Date', 'Status', 'Amount', '']);
      expect(screen.queryByText('bcrt1qfirst')).toBeNull();
      expect(screen.queryByText('Sent')).toBeNull();
      expect(screen.queryByText('ECX')).toBeNull();
      expect(screen.getByText('+0.0007,0000')).toBeTruthy();
      expect(screen.getByText('Unconfirmed')).toBeTruthy();
    } finally {
      window.matchMedia = matchMedia;
    }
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
