import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { PanelLayer, StepLayer } from '@/components/modern/layer';
import { Columns, Panel } from '@/components/modern/page';
import { Step } from '@/components/modern/step';

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
});

function setWidth(phone: boolean) {
  vi.spyOn(window, 'matchMedia').mockImplementation(
    (query: string) =>
      ({
        matches: phone && query === '(max-width: 639px)',
        media: query,
        addEventListener: () => {},
        removeEventListener: () => {},
      }) as unknown as MediaQueryList,
  );
}

function sheetParts() {
  const aside = screen.getByRole('complementary', { name: 'Panel' });
  Object.defineProperty(aside, 'offsetHeight', { value: 400 });
  aside.setPointerCapture = () => {};
  const body = aside.querySelector<HTMLElement>('[data-sheet-scroll]');
  if (!body) {
    throw new Error('the panel has no scroll body');
  }
  return { aside, body };
}

function drag(target: HTMLElement, from: number, to: number) {
  fireEvent.pointerDown(target, { pointerType: 'mouse', button: 0, clientY: from });
  fireEvent.pointerMove(target, { pointerType: 'mouse', buttons: 1, clientY: to });
  fireEvent.pointerUp(target, { pointerType: 'mouse', clientY: to });
}

describe('layers', () => {
  it('shows a step over the whole window', () => {
    const { container } = render(
      <StepLayer>
        <Step title="Import Descriptor" />
      </StepLayer>,
    );
    expect(screen.getByRole('region', { name: 'Import Descriptor' })).toBeTruthy();
    expect((container.firstChild as HTMLElement).className).toContain('fixed inset-0');
  });

  it('shows a panel at the right, over a scrim', () => {
    render(
      <PanelLayer>
        <Panel title="Encrypt Wallet" onClose={null} />
      </PanelLayer>,
    );
    const aside = screen.getByRole('complementary', { name: 'Panel' });
    expect(aside.className).toContain('fixed');
    expect(screen.getByRole('region', { name: 'Encrypt Wallet' })).toBeTruthy();
  });
});

describe('phone sheet', () => {
  it('slides up, and slides down before the close of its close button', async () => {
    setWidth(true);
    const onClose = vi.fn();
    render(
      <PanelLayer>
        <Panel title="Transaction" onClose={onClose} />
      </PanelLayer>,
    );
    const { aside } = sheetParts();
    expect(aside.style.transform).toBe('translateY(0px)');
    fireEvent.click(screen.getByRole('button', { name: 'Close' }));
    expect(aside.style.transform).toBe('translateY(100%)');
    expect(onClose).not.toHaveBeenCalled();
    await waitFor(() => expect(onClose).toHaveBeenCalledTimes(1));
  });

  it('closes on a drag down past half its height, and not on a drag in a scrolled body', async () => {
    setWidth(true);
    const onClose = vi.fn();
    render(
      <Columns panel={<Panel title="Transaction" onClose={onClose} />}>
        <p>page</p>
      </Columns>,
    );
    const { aside, body } = sheetParts();
    Object.defineProperty(body, 'scrollTop', { value: 50, configurable: true });
    drag(body, 100, 400);
    expect(aside.style.transform).toBe('translateY(0px)');

    Object.defineProperty(body, 'scrollTop', { value: 0, configurable: true });
    drag(body, 100, 400);
    await waitFor(() => expect(onClose).toHaveBeenCalledTimes(1));
  });

  it('stays open on a drag while an action runs', () => {
    setWidth(true);
    const onClose = vi.fn();
    render(
      <PanelLayer>
        <Panel title="Send" onClose={onClose} busy />
      </PanelLayer>,
    );
    const { aside } = sheetParts();
    drag(aside, 100, 400);
    expect(aside.style.transform).toBe('translateY(0px)');
    expect(onClose).not.toHaveBeenCalled();
  });

  it('closes at once and moves nothing on desktop', () => {
    setWidth(false);
    const onClose = vi.fn();
    render(
      <PanelLayer>
        <Panel title="Transaction" onClose={onClose} />
      </PanelLayer>,
    );
    const { aside } = sheetParts();
    drag(aside, 100, 400);
    expect(aside.style.transform).toBe('');
    fireEvent.click(screen.getByRole('button', { name: 'Close' }));
    expect(onClose).toHaveBeenCalledTimes(1);
  });
});
