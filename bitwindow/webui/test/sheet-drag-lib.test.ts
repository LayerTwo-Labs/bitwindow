import { describe, expect, it } from 'vitest';
import { FLING_VELOCITY, SheetDrag, shouldClose } from '@/lib/sheet-drag';

function dragTo(drag: SheetDrag, from: number, to: number, startTime: number, ms: number) {
  const steps = 10;
  for (let i = 1; i <= steps; i++) {
    drag.move(startTime + (ms * i) / steps, from + ((to - from) * i) / steps, true);
  }
}

describe('sheet close rule', () => {
  it('closes past half the sheet height', () => {
    expect(shouldClose(201, 400, 0)).toBe(true);
    expect(shouldClose(200, 400, 0)).toBe(false);
    expect(shouldClose(80, 400, 0)).toBe(false);
  });

  it('closes on a fast flick down, also on a short drag', () => {
    expect(shouldClose(30, 400, FLING_VELOCITY + 1)).toBe(true);
    expect(shouldClose(30, 400, FLING_VELOCITY)).toBe(false);
    expect(shouldClose(30, 400, -2000)).toBe(false);
  });
});

describe('sheet drag', () => {
  it('follows the finger down and stops at the open place on a move up', () => {
    const drag = new SheetDrag(0, 100);
    expect(drag.move(10, 160, true)).toBe(true);
    expect(drag.offset).toBe(60);
    drag.move(20, 0, true);
    expect(drag.offset).toBe(0);
    expect(drag.dragging).toBe(false);
  });

  it('does not take a first move up', () => {
    const drag = new SheetDrag(0, 100);
    expect(drag.move(10, 80, true)).toBe(false);
    expect(drag.dragging).toBe(false);
  });

  it('leaves a drag in a scrolled list to the list, so the sheet stays open', () => {
    const drag = new SheetDrag(0, 100);
    for (let i = 1; i <= 10; i++) {
      expect(drag.move(i * 10, 100 + i * 30, false)).toBe(false);
    }
    expect(drag.offset).toBe(0);
    expect(drag.dragging).toBe(false);
  });

  it('takes over when the list reaches its top during the drag', () => {
    const drag = new SheetDrag(0, 100);
    drag.move(10, 140, false);
    expect(drag.move(20, 180, true)).toBe(true);
    expect(drag.offset).toBe(40);
  });

  it('gives the speed of the last 100 ms', () => {
    const fast = new SheetDrag(0, 0);
    dragTo(fast, 0, 100, 0, 100);
    expect(fast.velocity(100)).toBeCloseTo(1000);
    expect(shouldClose(fast.offset, 400, fast.velocity(100))).toBe(true);

    const slow = new SheetDrag(0, 0);
    dragTo(slow, 0, 100, 0, 1000);
    expect(slow.velocity(1000)).toBeCloseTo(100);
    expect(shouldClose(slow.offset, 400, slow.velocity(1000))).toBe(false);
  });

  it('counts a fast flick after a hold at the start', () => {
    const drag = new SheetDrag(0, 0);
    dragTo(drag, 0, 100, 500, 80);
    expect(drag.velocity(580)).toBeGreaterThan(FLING_VELOCITY);
  });

  it('gives no speed after a hold before the release', () => {
    const drag = new SheetDrag(0, 0);
    dragTo(drag, 0, 100, 0, 100);
    expect(drag.velocity(400)).toBe(0);
  });
});
