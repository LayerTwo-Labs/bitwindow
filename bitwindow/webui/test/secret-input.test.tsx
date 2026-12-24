import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it } from 'vitest';
import { SecretInput } from '@/components/ui';

afterEach(cleanup);

function Field() {
  const [value, setValue] = useState('');
  return (
    <SecretInput aria-label="Secret" autoComplete="new-password" value={value} onChange={(e) => setValue(e.target.value)} />
  );
}

const field = () => screen.getByLabelText('Secret') as HTMLInputElement;

describe('SecretInput', () => {
  it('starts hidden and toggles the text', () => {
    render(<Field />);
    expect(field().type).toBe('password');
    const show = screen.getByRole('button', { name: 'Show password' });
    expect(show.getAttribute('aria-pressed')).toBe('false');
    expect(show.getAttribute('type')).toBe('button');

    fireEvent.click(show);
    expect(field().type).toBe('text');
    const hide = screen.getByRole('button', { name: 'Hide password' });
    expect(hide.getAttribute('aria-pressed')).toBe('true');

    fireEvent.click(hide);
    expect(field().type).toBe('password');
    expect(screen.getByRole('button', { name: 'Show password' }).getAttribute('aria-pressed')).toBe('false');
  });

  it('keeps the autocomplete token in both states', () => {
    render(<Field />);
    expect(field().getAttribute('autocomplete')).toBe('new-password');
    fireEvent.click(screen.getByRole('button', { name: 'Show password' }));
    expect(field().getAttribute('autocomplete')).toBe('new-password');
  });

  it('never writes the secret into an attribute', () => {
    const { container } = render(<Field />);
    fireEvent.change(field(), { target: { value: 'hunter2' } });
    fireEvent.click(screen.getByRole('button', { name: 'Show password' }));
    fireEvent.click(screen.getByRole('button', { name: 'Hide password' }));
    expect(field().value).toBe('hunter2');
    expect(container.innerHTML).not.toContain('hunter2');
  });

  it('takes a new value from the parent', () => {
    function Reset() {
      const [value, setValue] = useState('');
      return (
        <>
          <SecretInput aria-label="Secret" autoComplete="off" value={value} onChange={(e) => setValue(e.target.value)} />
          <button type="button" onClick={() => setValue('')}>
            Clear
          </button>
        </>
      );
    }
    render(<Reset />);
    fireEvent.change(field(), { target: { value: 'hunter2' } });
    expect(field().value).toBe('hunter2');
    fireEvent.click(screen.getByRole('button', { name: 'Clear' }));
    expect(field().value).toBe('');
  });
});
