'use client';

import { type ReactNode, useCallback, useEffect, useId, useLayoutEffect, useRef } from 'react';
import { createPortal } from 'react-dom';
import { RoundButton } from '@/components/modern/parts';
import { cx } from '@/components/ui';
import { SHEET_CLOSE_MS, SHEET_EASE, SHEET_OPEN_MS, SheetDrag, shouldClose } from '@/lib/sheet-drag';

const reduceMotion = () => window.matchMedia?.('(prefers-reduced-motion: reduce)').matches ?? false;

const atTop = (list: HTMLElement | null, inList: boolean) => !inList || (list?.scrollTop ?? 0) <= 0;

const onListButton = (list: HTMLElement | null, target: EventTarget | null) =>
  target instanceof Element && !!list?.contains(target) && !!target.closest('button');

/**
 * A phone sheet that slides up from the bottom. A swipe down, Escape, the scrim or the grabber closes it.
 * children gets the close function, so a row can slide the sheet down too.
 */
export function BottomSheet({
  title,
  panelHead = true,
  onClose,
  children,
}: {
  title: string;
  /** False names the sheet for a screen reader only. True shows a close button and the title over the children. */
  panelHead?: boolean;
  onClose: () => void;
  children: (close: () => void) => ReactNode;
}) {
  const titleId = useId();
  const root = useRef<HTMLDivElement>(null);
  const scrim = useRef<HTMLDivElement>(null);
  const sheet = useRef<HTMLDivElement>(null);
  const list = useRef<HTMLDivElement>(null);
  const closing = useRef(false);
  const closeTimer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const latestClose = useRef(onClose);
  latestClose.current = onClose;

  const place = useCallback((offset: number | null, ms: number) => {
    const s = sheet.current;
    const b = scrim.current;
    if (!s || !b) {
      return;
    }
    const time = reduceMotion() ? 0 : ms;
    s.style.transition = time ? `transform ${time}ms ${SHEET_EASE}` : 'none';
    b.style.transition = time ? `opacity ${time}ms ${SHEET_EASE}` : 'none';
    s.style.transform = offset === null ? 'translateY(100%)' : `translateY(${offset}px)`;
    b.style.opacity = offset === null ? '0' : String(Math.max(0, 1 - offset / (s.offsetHeight || 1)));
  }, []);

  const close = useCallback(() => {
    if (closing.current) {
      return;
    }
    closing.current = true;
    if (root.current) {
      root.current.style.pointerEvents = 'none';
    }
    place(null, SHEET_CLOSE_MS);
    closeTimer.current = setTimeout(() => latestClose.current(), reduceMotion() ? 0 : SHEET_CLOSE_MS);
  }, [place]);

  useLayoutEffect(() => {
    place(null, 0);
    sheet.current?.getBoundingClientRect();
    place(0, SHEET_OPEN_MS);
    return () => clearTimeout(closeTimer.current);
  }, [place]);

  useEffect(() => {
    const previous = document.activeElement as HTMLElement | null;
    const overflow = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    sheet.current?.focus();
    const keyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        close();
      }
    };
    document.addEventListener('keydown', keyDown);
    return () => {
      document.removeEventListener('keydown', keyDown);
      document.body.style.overflow = overflow;
      previous?.focus();
    };
  }, [close]);

  const follow = useCallback((offset: number) => {
    const s = sheet.current;
    const b = scrim.current;
    if (!s || !b) {
      return;
    }
    s.style.transition = 'none';
    b.style.transition = 'none';
    s.style.transform = `translateY(${offset}px)`;
    b.style.opacity = String(Math.max(0, 1 - offset / (s.offsetHeight || 1)));
  }, []);

  const release = useCallback(
    (drag: SheetDrag, time: number) => {
      if (!drag.dragging) {
        return;
      }
      if (shouldClose(drag.offset, sheet.current?.offsetHeight ?? 0, drag.velocity(time))) {
        close();
      } else {
        place(0, SHEET_OPEN_MS);
      }
    },
    [close, place],
  );

  useEffect(() => {
    const el = root.current;
    if (!el) {
      return;
    }
    let drag: SheetDrag | undefined;
    let inList = false;
    let onButton = false;
    const start = (e: TouchEvent) => {
      const touch = e.touches[0];
      const target = e.target as Node;
      if (drag?.dragging) {
        place(0, SHEET_OPEN_MS);
      }
      drag = undefined;
      inList = !!list.current?.contains(target);
      onButton = onListButton(list.current, target);
      if (!onButton && e.touches.length === 1 && touch && !closing.current && sheet.current?.contains(target)) {
        drag = new SheetDrag(e.timeStamp, touch.clientY);
      }
    };
    const move = (e: TouchEvent) => {
      const touch = e.touches[0];
      if (!drag || !touch) {
        if (e.cancelable && !onButton) {
          e.preventDefault();
        }
        return;
      }
      if (drag.move(e.timeStamp, touch.clientY, e.cancelable && atTop(list.current, inList))) {
        e.preventDefault();
        follow(drag.offset);
      } else if (!inList && e.cancelable) {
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
  }, [follow, place, release]);

  const mouse = useRef<{ drag: SheetDrag; inList: boolean } | undefined>(undefined);
  const dragged = useRef(false);

  return createPortal(
    <div ref={root} className="fixed inset-0 z-50 flex flex-col justify-end overscroll-none">
      <div ref={scrim} aria-hidden className="absolute inset-0 bg-black/55 backdrop-blur-[6px]" onMouseDown={() => close()} />
      <div
        ref={sheet}
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        tabIndex={-1}
        className="relative flex max-h-[calc(100dvh-32px-env(safe-area-inset-top))] flex-col rounded-t-[20px] bg-surface pb-[env(safe-area-inset-bottom)] outline-none will-change-transform"
        onDragStart={(e) => e.preventDefault()}
        onPointerDown={(e) => {
          dragged.current = false;
          if (e.pointerType === 'touch' || e.button !== 0 || closing.current || onListButton(list.current, e.target)) {
            return;
          }
          mouse.current = {
            drag: new SheetDrag(e.timeStamp, e.clientY),
            inList: !!list.current?.contains(e.target as Node),
          };
        }}
        onPointerMove={(e) => {
          const m = mouse.current;
          if (!m) {
            return;
          }
          if (e.buttons === 0) {
            mouse.current = undefined;
            release(m.drag, e.timeStamp);
            return;
          }
          const was = m.drag.dragging;
          if (m.drag.move(e.timeStamp, e.clientY, atTop(list.current, m.inList))) {
            if (!was) {
              e.currentTarget.setPointerCapture(e.pointerId);
              dragged.current = true;
            }
            follow(m.drag.offset);
          }
        }}
        onPointerUp={(e) => {
          const m = mouse.current;
          mouse.current = undefined;
          if (m) {
            release(m.drag, e.timeStamp);
          }
        }}
        onPointerCancel={(e) => {
          const m = mouse.current;
          mouse.current = undefined;
          if (m) {
            release(m.drag, e.timeStamp);
          }
        }}
        onClickCapture={(e) => {
          if (dragged.current) {
            dragged.current = false;
            e.preventDefault();
            e.stopPropagation();
          }
        }}
      >
        {panelHead ? (
          <div aria-hidden className="flex shrink-0 justify-center pt-2">
            <span className="h-[5px] w-9 rounded-[3px] bg-line" />
          </div>
        ) : (
          <button type="button" aria-label="Close" className="flex shrink-0 justify-center pt-2" onClick={close}>
            <span className="h-[5px] w-9 rounded-[3px] bg-line" />
          </button>
        )}
        {panelHead ? (
          <div className="flex shrink-0 items-center px-5 py-4">
            <RoundButton icon="x" label="Close" iconSize={16} onCard onClick={close} />
            <h2 id={titleId} className="line-clamp-3 min-w-0 flex-1 px-3 text-center text-[18px] leading-[1.25] font-medium">
              {title}
            </h2>
            <span className="size-11 shrink-0" />
          </div>
        ) : (
          <h2 id={titleId} className="sr-only">
            {title}
          </h2>
        )}
        <div ref={list} className={cx('flex min-h-0 flex-col overflow-y-auto overscroll-none', panelHead ? 'px-5 pb-5' : 'px-5 py-3')}>
          {children(close)}
        </div>
      </div>
    </div>,
    document.body,
  );
}
