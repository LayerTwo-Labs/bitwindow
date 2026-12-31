import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { LoginForm } from '@/components/login-form';
import { readSession } from '@/lib/token';

const replace = vi.fn();
vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ replace }), usePathname: () => '/' }));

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
    window.history.replaceState(null, '', '/login');
    render(<LoginForm logIn={logIn} />);
    const input = screen.getByLabelText('Login token') as HTMLInputElement;
    expect(input.type).toBe('password');
    fireEvent.change(input, { target: { value: ' cookie-token ' } });
    fireEvent.click(screen.getByRole('button', { name: 'Sign in' }));
    await waitFor(() => expect(replace).toHaveBeenCalledWith('/'));
    expect(logIn).toHaveBeenCalledWith('cookie-token');
    expect(readSession()).toEqual(session);
    expect(JSON.stringify({ ...localStorage, ...sessionStorage })).not.toContain('cookie-token');
    expect(input.value).toBe('');
    expect(document.body.textContent).not.toContain('cookie-token');
  });

  it('keeps a refused token out of storage', async () => {
    render(<LoginForm logIn={vi.fn().mockResolvedValue({ error: 'drivechaind refused the token.' })} />);
    fireEvent.change(screen.getByLabelText('Login token'), { target: { value: 'wrong' } });
    fireEvent.click(screen.getByRole('button', { name: 'Sign in' }));
    expect(await screen.findByText('drivechaind refused the token.')).toBeTruthy();
    expect(readSession()).toBeNull();
    expect(sessionStorage.length + localStorage.length).toBe(0);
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
