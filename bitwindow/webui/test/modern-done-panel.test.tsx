import { readdirSync, readFileSync } from 'node:fs';
import { join, relative } from 'node:path';
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { DonePanel } from '@/components/modern/page';

afterEach(cleanup);

describe('DonePanel', () => {
  it('shows only the Done button as a way out', () => {
    const onDone = vi.fn();
    render(
      <DonePanel title="Fee" onDone={onDone}>
        <p>body</p>
      </DonePanel>,
    );
    expect(screen.queryByRole('button', { name: 'Close' })).toBeNull();
    expect(screen.queryByRole('button', { name: 'Back' })).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Done' }));
    expect(onDone).toHaveBeenCalledOnce();
  });

  it('does onDone on Escape', () => {
    const onDone = vi.fn();
    render(<DonePanel onDone={onDone} />);
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(onDone).toHaveBeenCalledOnce();
  });

  it('does onDismiss on Escape, and dims Done while onDone is null', () => {
    const onDismiss = vi.fn();
    render(<DonePanel title="New Decision" onDone={null} onDismiss={onDismiss} error="Type a header" />);
    expect((screen.getByRole('button', { name: 'Done' }) as HTMLButtonElement).disabled).toBe(true);
    expect(screen.getByRole('alert').textContent).toBe('Type a header');
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(onDismiss).toHaveBeenCalledOnce();
  });
});

describe('Done buttons', () => {
  const root = join(__dirname, '..', 'src', 'components');
  const files = (dir: string): string[] =>
    readdirSync(dir, { withFileTypes: true }).flatMap((e) =>
      e.isDirectory() ? files(join(dir, e.name)) : e.name.endsWith('.tsx') ? [join(dir, e.name)] : [],
    );
  // These Done buttons are not in a Panel, so no close button shows with them.
  const outsidePanels = ['modern/page.tsx', 'homepage.tsx', 'create-wallet.tsx', 'truthcoin-channels.tsx'];

  it('show in a Panel only through DonePanel', () => {
    const found = files(root)
      .filter((f) => readFileSync(f, 'utf8').includes('label="Done"'))
      .map((f) => relative(root, f));
    expect(found.filter((f) => !outsidePanels.includes(f))).toEqual([]);
  });
});
