// @vitest-environment node
import { describe, expect, it } from 'vitest';
import { scanFrame } from '@/components/ur-scanner';
import { bytesToBase64 } from '@/lib/psbt';
import { encodePsbtFrames, UrDecoder } from '@/lib/ur';
import { type QrMatrix, qrDecode, qrEncode } from '@/lib/wallet-core';
import { loadWalletCoreBeforeAll } from './wallet-core-wasm';

loadWalletCoreBeforeAll();

/** The matrix uqr 0.1.3 gave for `encode('HELLO WORLD', { border: 0 })`. */
const helloWorld = [
  '#######...#.#.#######',
  '#.....#.#.#.#.#.....#',
  '#.###.#.#.##..#.###.#',
  '#.###.#.....#.#.###.#',
  '#.###.#.#####.#.###.#',
  '#.....#.###...#.....#',
  '#######.#.#.#.#######',
  '........#............',
  '##.#..##..###.###.##.',
  '###.##..#.##....#...#',
  '#.#...#..#.#.##..#.#.',
  '#.####.###..####..###',
  '...#####.###..###.#.#',
  '........#....##.#.###',
  '#######.#..##.##..#.#',
  '#.....#...#...##.#...',
  '#.###.#..##.####.##.#',
  '#.###.#.#.#..###.#.##',
  '#.###.#...##.###.#..#',
  '#.....#.#.###...##..#',
  '#######.#.#..#.#.#...',
];

function rows(code: QrMatrix): string[] {
  return Array.from({ length: code.size }, (_, y) =>
    Array.from(code.modules.subarray(y * code.size, (y + 1) * code.size), (m) => (m ? '#' : '.')).join(''),
  );
}

/** `code` as black on white RGBA pixels, `scale` pixels a module, with a 4-module quiet zone. */
function frame(code: QrMatrix, scale = 3): { rgba: Uint8ClampedArray; side: number } {
  const side = (code.size + 8) * scale;
  const rgba = new Uint8ClampedArray(side * side * 4).fill(255);
  for (let y = 0; y < side; y++) {
    for (let x = 0; x < side; x++) {
      const mx = Math.floor(x / scale) - 4;
      const my = Math.floor(y / scale) - 4;
      if (mx >= 0 && my >= 0 && mx < code.size && my < code.size && code.modules[my * code.size + mx]) {
        rgba.fill(0, (y * side + x) * 4, (y * side + x) * 4 + 3);
      }
    }
  }
  return { rgba, side };
}

describe('qrEncode', () => {
  it('gives the matrix of uqr', () => {
    expect(rows(qrEncode('HELLO WORLD'))).toEqual(helloWorld);
  });

  it('refuses text that does not fit', () => {
    expect(qrEncode('a'.repeat(2953)).size).toBe(177);
    expect(() => qrEncode('a'.repeat(2954))).toThrow('text does not fit in a QR code');
  });
});

describe('qrDecode', () => {
  it('reads what qrEncode wrote', () => {
    const text = 'bitcoin:tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx?amount=0.001&label=Café';
    const { rgba, side } = frame(qrEncode(text));
    expect(qrDecode(rgba, side, side)).toBe(text);
  });

  it('reads a frame that starts inside a larger buffer', () => {
    const { rgba, side } = frame(qrEncode('HELLO WORLD'));
    const buffer = new Uint8ClampedArray(rgba.length + 8);
    buffer.set(rgba, 8);
    expect(qrDecode(buffer.subarray(8), side, side)).toBe('HELLO WORLD');
  });

  it('finds no code in a blank frame', () => {
    expect(qrDecode(new Uint8ClampedArray(64 * 48 * 4).fill(255), 64, 48)).toBeUndefined();
  });

  it('refuses a buffer of the wrong size', () => {
    expect(() => qrDecode(new Uint8ClampedArray(15), 2, 2)).toThrow('needs 16 RGBA bytes, got 15');
  });

  it('puts an animated UR PSBT back together from the pixels', () => {
    const psbt = Uint8Array.from({ length: 900 }, (_, i) => (i * 13 + 7) & 0xff);
    let decoder = new UrDecoder();
    let done: string | null = null;
    for (const part of encodePsbtFrames(psbt, 200)) {
      const { rgba, side } = frame(qrEncode(part.toUpperCase()));
      const step = scanFrame(decoder, qrDecode(rgba, side, side) ?? '');
      decoder = step.decoder;
      done = step.done;
    }
    expect(done).toBe(bytesToBase64(psbt));
  });
});
