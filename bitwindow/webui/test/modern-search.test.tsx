import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ToolPage } from '@/components/modern/page';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ back: vi.fn(), push: vi.fn(), replace: vi.fn() }),
}));

afterEach(cleanup);

describe('ToolPage search', () => {
  it('submits the search on Enter', () => {
    const submit = vi.fn();
    render(
      <ToolPage title="Blocks" search={{ query: '7', onQuery: () => {}, placeholder: 'Height', onSubmit: submit }}>
        <div />
      </ToolPage>,
    );
    fireEvent.keyDown(screen.getByPlaceholderText('Height'), { key: 'Enter' });
    expect(submit).toHaveBeenCalledTimes(1);
  });
});
