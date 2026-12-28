import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { DebugCard, StateRow } from '@/components/modern/debug';
import { readFailure } from '@/lib/debug';

afterEach(cleanup);

describe('DebugCard', () => {
  it('shows the title and each label with its value', () => {
    render(<DebugCard section={{ title: 'General Info', rows: [['Chain', 'regtest'], ['Headers', '12']] }} />);
    expect(screen.getByRole('heading', { name: 'General Info' })).toBeTruthy();
    expect(screen.getByText('Chain').nextElementSibling?.textContent).toBe('regtest');
    expect(screen.getByText('Headers').nextElementSibling?.textContent).toBe('12');
  });
});

describe('StateRow', () => {
  it('shows the state, and is a button only with a tap', () => {
    const onClick = vi.fn();
    const { rerender } = render(<StateRow icon="fileText" title="Thunder" state="OK" tone="success" />);
    expect(screen.queryByRole('button')).toBeNull();
    expect(screen.getByText('OK')).toBeTruthy();
    rerender(<StateRow icon="fileText" title="Thunder" subtitle="v1" state="Mismatch" tone="error" onClick={onClick} />);
    fireEvent.click(screen.getByRole('button', { name: /Thunder/ }));
    expect(onClick).toHaveBeenCalledOnce();
    expect(screen.getByRole('button').textContent).toBe('Thunderv1Mismatch');
  });
});

describe('readFailure', () => {
  it('ends the reason with one full stop', () => {
    expect(readFailure('Could not read the peers', 'Core is down')).toBe('Could not read the peers. Core is down.');
    expect(readFailure('Could not read the peers', 'Core is down!')).toBe('Could not read the peers. Core is down!');
  });
});
