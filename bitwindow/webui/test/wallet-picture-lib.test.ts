import { describe, expect, it } from 'vitest';
import { clampOffset, coverScale, drawRect, picturePathOf, pngDataUrl, zoomAfter } from '@/lib/wallet-picture';

describe('wallet picture', () => {
  it('reads the picture path of a gradient', () => {
    expect(picturePathOf('{"picture_path":"/bw/wallet_pictures/w1-1.png","colors":[]}')).toBe('/bw/wallet_pictures/w1-1.png');
    expect(picturePathOf('{"colors":[]}')).toBe('');
    expect(picturePathOf('')).toBe('');
    expect(picturePathOf('{"picture_path":3}')).toBe('');
  });

  it('covers the window with the short side', () => {
    expect(coverScale({ width: 400, height: 200 }, 100)).toBe(0.5);
    expect(coverScale({ width: 100, height: 300 }, 100)).toBe(1);
  });

  it('keeps the picture over the whole window', () => {
    expect(clampOffset({ x: 500, y: -500 }, { width: 200, height: 100 }, 100)).toEqual({ x: 50, y: -0 });
    expect(clampOffset({ x: 10, y: 10 }, { width: 100, height: 100 }, 100)).toEqual({ x: 0, y: 0 });
  });

  it('zooms between 1 and 8', () => {
    expect(zoomAfter(1, 10)).toBe(1);
    expect(zoomAfter(1, -10)).toBeCloseTo(1.05);
    expect(zoomAfter(8, -10)).toBe(8);
  });

  it('draws what the window shows', () => {
    expect(drawRect({ width: 200, height: 100 }, 100, 1, { x: 0, y: 0 }, 400)).toEqual({ x: -200, y: 0, width: 800, height: 400 });
    expect(drawRect({ width: 200, height: 100 }, 100, 1, { x: 50, y: 0 }, 400)).toEqual({ x: 0, y: 0, width: 800, height: 400 });
  });

  it('encodes a PNG as a data URL', () => {
    expect(pngDataUrl(new Uint8Array([137, 80, 78, 71]))).toBe('data:image/png;base64,iVBORw==');
  });
});
