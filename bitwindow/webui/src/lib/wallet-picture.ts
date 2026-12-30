export type Offset = { x: number; y: number };
export type Size = { width: number; height: number };

const largestSide = 432;
const smallestSide = 120;
const stepChrome = 380;

/** The side of the round window in a window of size, in px: it fills the step card, and keeps the step on a low window. */
export function pictureSideFor(size: Size): number {
  return Math.min(largestSide, Math.max(smallestSide, Math.min(size.width - 96, size.height - stepChrome)));
}

/** The side of the saved picture, in px. */
export const pictureOutput = 432;

/** The picture path the app saved in a wallet gradient, empty when it has none. */
export function picturePathOf(gradientJson: string): string {
  try {
    const value = (JSON.parse(gradientJson) ?? {}) as { picture_path?: unknown };
    return typeof value.picture_path === 'string' ? value.picture_path : '';
  } catch {
    return '';
  }
}

/** The scale that covers a window of side px with the short side of the picture. */
export function coverScale(image: Size, side: number): number {
  return side / Math.min(image.width, image.height);
}

/** Keeps the picture over the whole window. */
export function clampOffset(offset: Offset, scaled: Size, side: number): Offset {
  const maxX = scaled.width > side ? (scaled.width - side) / 2 : 0;
  const maxY = scaled.height > side ? (scaled.height - side) / 2 : 0;
  return { x: Math.min(maxX, Math.max(-maxX, offset.x)), y: Math.min(maxY, Math.max(-maxY, offset.y)) };
}

/** The zoom after one scroll step. 1 covers the window. */
export function zoomAfter(zoom: number, scrollDelta: number): number {
  return Math.min(8, Math.max(1, zoom * (scrollDelta > 0 ? 0.95 : 1.05)));
}

/** Where the picture goes on a square canvas of out px, so the canvas shows what the window shows. */
export function drawRect(image: Size, side: number, zoom: number, offset: Offset, out: number): { x: number; y: number; width: number; height: number } {
  const scale = coverScale(image, side) * zoom;
  const f = out / side;
  const width = image.width * scale;
  const height = image.height * scale;
  return { x: (side / 2 + offset.x - width / 2) * f, y: (side / 2 + offset.y - height / 2) * f, width: width * f, height: height * f };
}

export function pngDataUrl(png: Uint8Array): string {
  let text = '';
  for (let i = 0; i < png.length; i += 0x8000) {
    text += String.fromCharCode(...png.subarray(i, i + 0x8000));
  }
  return `data:image/png;base64,${btoa(text)}`;
}
