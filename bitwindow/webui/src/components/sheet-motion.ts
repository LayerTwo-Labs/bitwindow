'use client';

import { type PointerEvent, type RefObject, useCallback, useEffect, useLayoutEffect, useRef } from 'react';
import { SHEET_CLOSE_MS, SHEET_EASE, SHEET_OPEN_MS, SheetDrag, shouldClose } from '@/lib/sheet-drag';

/** Marks the element in a sheet that scrolls, as data-sheet-scroll. A drag in it moves the sheet only from its top. */
const sheetScrollAttribute = 'data-sheet-scroll';

const reduceMotion = () => window.matchMedia?.('(prefers-reduced-motion: reduce)').matches ?? false;

const scrollerOf = (sheet: HTMLElement | null, target: EventTarget | null): HTMLElement | null => {
  if (!(target instanceof Element)) {
    return null;
  }
  const found = target.closest<HTMLElement>(`[${sheetScrollAttribute}]`);
  return found && sheet?.contains(found) ? found : null;
};

const atTop = (scroller: HTMLElement | null) => (scroller?.scrollTop ?? 0) <= 0;

const onScrollerButton = (scroller: HTMLElement | null, target: EventTarget | null) =>
  scroller !== null && target instanceof Element && !!target.closest('button');

export interface SheetMotionOptions {
  /** False leaves the elements alone, such as at desktop width. */
  enabled: boolean;
  /** Called after the slide down. */
  onClose: () => void;
  /** False stops a drag or a close, such as while an action runs. */
  canClose?: () => boolean;
}

export interface SheetPointerHandlers {
  onDragStart: (e: { preventDefault: () => void }) => void;
  onPointerDown: (e: PointerEvent<HTMLElement>) => void;
  onPointerMove: (e: PointerEvent<HTMLElement>) => void;
  onPointerUp: (e: PointerEvent<HTMLElement>) => void;
  onPointerCancel: (e: PointerEvent<HTMLElement>) => void;
  onClickCapture: (e: { preventDefault: () => void; stopPropagation: () => void }) => void;
}

export interface SheetMotion<T extends HTMLElement> {
  /** The element that takes the touches. Default: the sheet. */
  root: RefObject<HTMLDivElement | null>;
  sheet: RefObject<T | null>;
  scrim: RefObject<HTMLDivElement | null>;
  /** Slides the sheet down, then calls onClose. */
  close: () => void;
  /** Slides the sheet up again after a close that did not unmount it. */
  reopen: () => void;
  pointer: SheetPointerHandlers;
}

/** The slide up, the drag down with the finger or the mouse, and the slide down of a phone bottom sheet. */
export function useSheetMotion<T extends HTMLElement = HTMLDivElement>({ enabled, onClose, canClose }: SheetMotionOptions): SheetMotion<T> {
  const root = useRef<HTMLDivElement>(null);
  const sheet = useRef<T>(null);
  const scrim = useRef<HTMLDivElement>(null);
  const closing = useRef(false);
  const closeTimer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const latestClose = useRef(onClose);
  latestClose.current = onClose;
  const latestCanClose = useRef(canClose);
  latestCanClose.current = canClose;
  const allowed = useCallback(() => latestCanClose.current?.() ?? true, []);

  const paint = useCallback((offset: number | null, ms: number | null) => {
    const s = sheet.current;
    if (!s) {
      return;
    }
    const b = scrim.current;
    const time = ms === null ? null : reduceMotion() ? 0 : ms;
    const transition = (property: string) => (time === null ? 'none' : time ? `${property} ${time}ms ${SHEET_EASE}` : 'none');
    s.style.transition = transition('transform');
    s.style.transform = offset === null ? 'translateY(100%)' : `translateY(${offset}px)`;
    if (b) {
      b.style.transition = transition('opacity');
      b.style.opacity = offset === null ? '0' : String(Math.max(0, 1 - offset / (s.offsetHeight || 1)));
    }
  }, []);

  const place = useCallback((offset: number | null, ms: number) => paint(offset, ms), [paint]);
  const follow = useCallback((offset: number) => paint(offset, null), [paint]);

  const close = useCallback(() => {
    if (!enabled) {
      latestClose.current();
      return;
    }
    if (closing.current || !allowed()) {
      return;
    }
    closing.current = true;
    const touches = root.current ?? sheet.current;
    if (touches) {
      touches.style.pointerEvents = 'none';
    }
    place(null, SHEET_CLOSE_MS);
    closeTimer.current = setTimeout(() => latestClose.current(), reduceMotion() ? 0 : SHEET_CLOSE_MS);
  }, [enabled, place, allowed]);

  const reopen = useCallback(() => {
    if (!enabled || !closing.current) {
      return;
    }
    clearTimeout(closeTimer.current);
    closing.current = false;
    const touches = root.current ?? sheet.current;
    if (touches) {
      touches.style.pointerEvents = '';
    }
    place(0, SHEET_OPEN_MS);
  }, [enabled, place]);

  useLayoutEffect(() => {
    const s = sheet.current;
    const b = scrim.current;
    if (!enabled) {
      return;
    }
    closing.current = false;
    place(null, 0);
    s?.getBoundingClientRect();
    place(0, SHEET_OPEN_MS);
    return () => {
      clearTimeout(closeTimer.current);
      for (const el of [s, b, root.current]) {
        if (el) {
          el.style.transition = '';
          el.style.transform = '';
          el.style.opacity = '';
          el.style.pointerEvents = '';
        }
      }
    };
  }, [enabled, place]);

  const release = useCallback(
    (drag: SheetDrag, time: number) => {
      if (!drag.dragging) {
        return;
      }
      if (allowed() && shouldClose(drag.offset, sheet.current?.offsetHeight ?? 0, drag.velocity(time))) {
        close();
      } else {
        place(0, SHEET_OPEN_MS);
      }
    },
    [close, place, allowed],
  );

  useEffect(() => {
    const el: HTMLElement | null = root.current ?? sheet.current;
    if (!enabled || !el) {
      return;
    }
    let drag: SheetDrag | undefined;
    let scroller: HTMLElement | null = null;
    let onButton = false;
    const start = (e: TouchEvent) => {
      const touch = e.touches[0];
      const target = e.target as Node;
      if (drag?.dragging) {
        place(0, SHEET_OPEN_MS);
      }
      drag = undefined;
      scroller = scrollerOf(sheet.current, e.target);
      onButton = onScrollerButton(scroller, e.target);
      if (!onButton && e.touches.length === 1 && touch && !closing.current && allowed() && sheet.current?.contains(target)) {
        drag = new SheetDrag(e.timeStamp, touch.clientY);
      }
    };
    const move = (e: TouchEvent) => {
      const touch = e.touches[0];
      if (!drag || !touch) {
        if (e.cancelable && !onButton && scroller === null) {
          e.preventDefault();
        }
        return;
      }
      if (drag.move(e.timeStamp, touch.clientY, e.cancelable && atTop(scroller))) {
        e.preventDefault();
        follow(drag.offset);
      } else if (scroller === null && e.cancelable) {
        e.preventDefault();
      }
    };
    const end = (e: TouchEvent) => {
      const done = drag;
      drag = undefined;
      if (done) {
        release(done, e.timeStamp);
      }
    };
    el.addEventListener('touchstart', start, { passive: true });
    el.addEventListener('touchmove', move, { passive: false });
    el.addEventListener('touchend', end);
    el.addEventListener('touchcancel', end);
    return () => {
      el.removeEventListener('touchstart', start);
      el.removeEventListener('touchmove', move);
      el.removeEventListener('touchend', end);
      el.removeEventListener('touchcancel', end);
    };
  }, [enabled, follow, place, release, allowed]);

  const mouse = useRef<{ drag: SheetDrag; scroller: HTMLElement | null } | undefined>(undefined);
  const dragged = useRef(false);
  const endMouse = (e: PointerEvent<HTMLElement>) => {
    const m = mouse.current;
    mouse.current = undefined;
    if (m) {
      release(m.drag, e.timeStamp);
    }
  };

  const pointer: SheetPointerHandlers = {
    onDragStart: (e) => {
      if (enabled) {
        e.preventDefault();
      }
    },
    onPointerDown: (e) => {
      dragged.current = false;
      if (!enabled || e.pointerType === 'touch' || e.button !== 0 || closing.current || !allowed()) {
        return;
      }
      const scroller = scrollerOf(sheet.current, e.target);
      if (onScrollerButton(scroller, e.target)) {
        return;
      }
      mouse.current = { drag: new SheetDrag(e.timeStamp, e.clientY), scroller };
    },
    onPointerMove: (e) => {
      const m = mouse.current;
      if (!m) {
        return;
      }
      if (e.buttons === 0) {
        endMouse(e);
        return;
      }
      const was = m.drag.dragging;
      if (m.drag.move(e.timeStamp, e.clientY, atTop(m.scroller))) {
        if (!was) {
          e.currentTarget.setPointerCapture(e.pointerId);
          dragged.current = true;
        }
        follow(m.drag.offset);
      }
    },
    onPointerUp: endMouse,
    onPointerCancel: endMouse,
    onClickCapture: (e) => {
      if (dragged.current) {
        dragged.current = false;
        e.preventDefault();
        e.stopPropagation();
      }
    },
  };

  return { root, sheet, scrim, close, reopen, pointer };
}
