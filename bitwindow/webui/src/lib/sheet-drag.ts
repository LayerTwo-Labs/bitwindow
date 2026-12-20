/** The time of the slide up that opens a bottom sheet, in ms. */
export const SHEET_OPEN_MS = 250;

/** The time of the slide down that closes a bottom sheet, in ms. */
export const SHEET_CLOSE_MS = 200;

/** The decelerate curve of the sheet slides. */
export const SHEET_EASE = 'cubic-bezier(0, 0, 0.2, 1)';

/** The speed down, in px a second, of a flick that closes the sheet. */
export const FLING_VELOCITY = 700;

/** The share of the sheet height that a drag must pass to close the sheet on release. */
export const CLOSE_SHARE = 0.5;

const SPEED_WINDOW_MS = 100;

/** True when a release closes the sheet: a fast flick down, or a drag past half the sheet height. */
export function shouldClose(offset: number, height: number, velocity: number): boolean {
  return velocity > FLING_VELOCITY || (height > 0 && offset > height * CLOSE_SHARE);
}

/** One drag on a bottom sheet. The sheet moves down with the finger and never above its open place. */
export class SheetDrag {
  offset = 0;
  dragging = false;
  private y: number;
  private samples: { time: number; y: number }[];

  constructor(time: number, y: number) {
    this.y = y;
    this.samples = [{ time, y }];
  }

  /**
   * Moves the finger to y. canDrag is false while the list in the sheet can scroll up.
   * Returns true when the sheet takes the move, false when the move belongs to the list.
   */
  move(time: number, y: number, canDrag: boolean): boolean {
    const delta = y - this.y;
    this.y = y;
    this.samples.push({ time, y });
    this.samples = this.samples.slice(-20);
    if (!this.dragging) {
      if (delta <= 0 || !canDrag) {
        return false;
      }
      this.dragging = true;
    }
    this.offset = Math.max(0, this.offset + delta);
    if (this.offset === 0 && delta < 0) {
      this.dragging = false;
    }
    return true;
  }

  /** The speed down at the release, in px a second, over about the last 100 ms. A hold before the release gives 0. */
  velocity(release: number): number {
    const last = this.samples[this.samples.length - 1];
    const end = Math.max(release, last.time);
    if (end - last.time > SPEED_WINDOW_MS) {
      return 0;
    }
    let base = this.samples[0];
    for (const s of this.samples) {
      if (end - s.time >= SPEED_WINDOW_MS) {
        base = s;
      }
    }
    const ms = Math.min(end - base.time, SPEED_WINDOW_MS);
    return ms > 0 ? ((last.y - base.y) * 1000) / ms : 0;
  }
}
