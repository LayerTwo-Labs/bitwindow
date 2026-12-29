import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { useElementSize } from '@/lib/element-size';

function Probe() {
  const [ref, size] = useElementSize<HTMLDivElement>();
  return <div ref={ref}>{`${size.width}x${size.height}`}</div>;
}

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
});

describe('useElementSize', () => {
  it('reads the layout size of the element, not its size after a transform', () => {
    vi.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockReturnValue(new DOMRect(0, 0, 0, 0));
    vi.spyOn(HTMLElement.prototype, 'offsetWidth', 'get').mockReturnValue(320);
    vi.spyOn(HTMLElement.prototype, 'offsetHeight', 'get').mockReturnValue(120);
    render(<Probe />);
    expect(screen.getByText('320x120')).toBeTruthy();
  });
});
