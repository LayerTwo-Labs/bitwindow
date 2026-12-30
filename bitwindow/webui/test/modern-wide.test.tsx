import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { useWide } from '@/components/modern/wide';

function Probe({ min }: { min: number }) {
  const [ref, wide] = useWide<HTMLDivElement>(min);
  return <div ref={ref}>{wide ? 'wide' : 'narrow'}</div>;
}

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
});

describe('useWide', () => {
  it('is true when the element is at least min wide', () => {
    vi.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockReturnValue(new DOMRect(0, 0, 900, 10));
    render(<Probe min={820} />);
    expect(screen.getByText('wide')).toBeTruthy();
  });

  it('is false when the element is narrower than min', () => {
    vi.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockReturnValue(new DOMRect(0, 0, 400, 10));
    render(<Probe min={820} />);
    expect(screen.getByText('narrow')).toBeTruthy();
  });
});
