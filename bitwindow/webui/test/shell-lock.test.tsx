import { renderHook } from '@testing-library/react';
import { describe, expect, it } from 'vitest';
import { useLockShell, useShellLocked } from '@/lib/shell-lock';

describe('shell lock', () => {
  it('holds the shell while the page holds it, and lets go when the page goes', () => {
    const shell = renderHook(() => useShellLocked());
    expect(shell.result.current).toBe(false);
    const page = renderHook(({ hold }) => useLockShell(hold), { initialProps: { hold: true } });
    shell.rerender();
    expect(shell.result.current).toBe(true);
    page.rerender({ hold: false });
    shell.rerender();
    expect(shell.result.current).toBe(false);
    page.rerender({ hold: true });
    page.unmount();
    shell.rerender();
    expect(shell.result.current).toBe(false);
  });
});
