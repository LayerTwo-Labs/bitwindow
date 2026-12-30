import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { LogRow } from '@/components/modern/log';

afterEach(cleanup);

const esc = String.fromCharCode(27);

describe('LogRow', () => {
  it('colours the ANSI spans of the message and shows the detail under it', () => {
    render(<LogRow message={`ok ${esc}[31mbad${esc}[0m end`} detail="12:00:01  frontend" />);
    expect(screen.getByText('bad').className).toContain('text-negative');
    expect(screen.getByText('12:00:01 frontend')).toBeTruthy();
  });

  it('shows stderr in red', () => {
    render(<LogRow message="boom" detail="" stderr />);
    expect(screen.getByText('boom').parentElement?.className).toContain('text-negative');
  });
});
