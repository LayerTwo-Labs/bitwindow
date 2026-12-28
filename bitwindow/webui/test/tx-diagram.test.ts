import { describe, expect, it } from 'vitest';
import { diagramAddress, diagramHit, inputCurve, knot, opReturnText, outputCurve, strokeWidth } from '@/lib/tx-diagram';

describe('transaction diagram', () => {
  it('scales a line by its part of the input, from 2 to 50 pixels', () => {
    expect(strokeWidth(0, 0)).toBe(3);
    expect(strokeWidth(1, 1000)).toBe(2);
    expect(strokeWidth(250, 1000)).toBe(30);
    expect(strokeWidth(1000, 1000)).toBe(50);
  });

  it('runs the inputs into the knot and the outputs out of it', () => {
    const k = knot(340, 300);
    const input = inputCurve(0, 1, 340, 300);
    const output = outputCurve(1, 3, 340, 300);
    expect([input.x0, input.y0, input.x3, input.y3]).toEqual([16, 150, k.left, 150]);
    expect([output.x0, output.y0, output.x3, output.y3]).toEqual([k.right, 150, 324, 150]);
  });

  it('finds the fee, an input and an output under the pointer', () => {
    expect(diagramHit(170, 150, 340, 300, [100], [60, 40], 100)).toEqual({ kind: 'fee' });
    expect(diagramHit(18, 150, 340, 300, [100], [60, 40], 100)).toEqual({ kind: 'input', index: 0 });
    const out = outputCurve(1, 2, 340, 300);
    expect(diagramHit(out.x3 - 1, out.y3, 340, 300, [100], [60, 40], 100)).toEqual({ kind: 'output', index: 1 });
    expect(diagramHit(170, 10, 340, 300, [100], [60, 40], 100)).toBeNull();
  });

  it('shortens an address', () => {
    expect(diagramAddress('')).toBe('???');
    expect(diagramAddress('bc1qshort')).toBe('bc1qshort');
    expect(diagramAddress('bcrt1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh')).toBe('bcrt1qxy...hx0wlh');
  });

  it('reads the text of an OP_RETURN, or its hex', () => {
    expect(opReturnText('6a0568656c6c6f')).toBe('hello');
    expect(opReturnText('6a020001')).toBe('0001');
    expect(opReturnText('76a9')).toBe('76a9');
  });
});
