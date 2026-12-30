import { cleanup, render } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { SeedAvatar } from '@/components/news-parts';

afterEach(cleanup);

function background(seed: string): string {
  const { container } = render(<SeedAvatar seed={seed} />);
  const style = (container.firstElementChild as HTMLElement).style.backgroundImage;
  cleanup();
  return style;
}

describe('SeedAvatar', () => {
  it('gives the same seed the same gradient each time', () => {
    const author = 'ab'.repeat(32);
    expect(background(author)).not.toBe('');
    expect(background(author)).toBe(background(author));
  });

  it('gives other seeds other gradients', () => {
    const seen = new Set(['a1a1a1a1', 'b2b2b2b2', 'c3c3c3c3', 'cd'.repeat(32)].map(background));
    expect(seen.size).toBeGreaterThan(1);
  });
});
