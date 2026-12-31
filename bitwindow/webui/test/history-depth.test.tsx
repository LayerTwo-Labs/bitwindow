import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { useBack } from '@/components/modern/page';
import { useTrackHistory } from '@/lib/history-depth';

const nav = vi.hoisted(() => ({ push: vi.fn(), back: vi.fn() }));

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: nav.push, back: nav.back, replace: vi.fn() }),
}));

afterEach(() => {
  cleanup();
  nav.push.mockReset();
  nav.back.mockReset();
});

function Page({ path }: { path: string }) {
  useTrackHistory(path);
  const back = useBack();
  return (
    <button type="button" onClick={back}>
      Back
    </button>
  );
}

function visit(paths: readonly (readonly [string, boolean])[]) {
  const view = render(<Page path={paths[0][0]} />);
  for (const [path, pop] of paths.slice(1)) {
    if (pop) {
      act(() => {
        window.dispatchEvent(new PopStateEvent('popstate'));
      });
    }
    view.rerender(<Page path={path} />);
  }
}

describe('useBack', () => {
  it('opens the tab of the page when no in-app entry is before it', () => {
    window.history.replaceState(null, '', '/address-book');
    visit([['/address-book', false]]);
    fireEvent.click(screen.getByRole('button', { name: 'Back' }));
    expect(nav.push).toHaveBeenCalledWith('/more');
    expect(nav.back).not.toHaveBeenCalled();
  });

  it('goes back in history after an in-app move', () => {
    visit([
      ['/more', false],
      ['/address-book', false],
    ]);
    fireEvent.click(screen.getByRole('button', { name: 'Back' }));
    expect(nav.back).toHaveBeenCalled();
    expect(nav.push).not.toHaveBeenCalled();
  });

  it('counts a browser back as one step less', () => {
    window.history.replaceState(null, '', '/address-book');
    visit([
      ['/address-book', false],
      ['/deniability', false],
      ['/address-book', true],
    ]);
    fireEvent.click(screen.getByRole('button', { name: 'Back' }));
    expect(nav.push).toHaveBeenCalledWith('/more');
    expect(nav.back).not.toHaveBeenCalled();
  });

  it('counts a browser forward as one step more', () => {
    visit([
      ['/', false],
      ['/settings', false],
      ['/', true],
      ['/settings', true],
    ]);
    fireEvent.click(screen.getByRole('button', { name: 'Back' }));
    expect(nav.back).toHaveBeenCalled();
    expect(nav.push).not.toHaveBeenCalled();
  });
});
