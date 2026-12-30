'use client';

import { type ReactNode, type RefObject, useEffect, useId } from 'react';
import { createPortal } from 'react-dom';
import { RoundButton } from '@/components/modern/parts';
import { useSheetMotion } from '@/components/sheet-motion';
import { cx } from '@/components/ui';

/** Keeps the sheet above the on-screen keyboard: the root follows the visual viewport while the keyboard covers the page. */
function useKeyboardFit(root: RefObject<HTMLDivElement | null>, sheet: RefObject<HTMLDivElement | null>) {
  useEffect(() => {
    const viewport = window.visualViewport;
    if (!viewport) {
      return;
    }
    const fitViewport = () => {
      const r = root.current;
      const s = sheet.current;
      if (!r || !s) {
        return;
      }
      const covered = viewport.height < window.innerHeight - 1;
      r.style.top = covered ? `${viewport.offsetTop}px` : '';
      r.style.height = covered ? `${viewport.height}px` : '';
      s.style.maxHeight = covered ? `${viewport.height - 32}px` : '';
    };
    fitViewport();
    viewport.addEventListener('resize', fitViewport);
    viewport.addEventListener('scroll', fitViewport);
    return () => {
      viewport.removeEventListener('resize', fitViewport);
      viewport.removeEventListener('scroll', fitViewport);
    };
  }, [root, sheet]);
}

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
  const motion = useSheetMotion({ enabled: true, onClose });
  const { close } = motion;

  useEffect(() => {
    const previous = document.activeElement as HTMLElement | null;
    const overflow = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    if (!motion.sheet.current?.contains(document.activeElement)) {
      motion.sheet.current?.focus();
    }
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
  }, [close, motion.sheet]);

  useKeyboardFit(motion.root, motion.sheet);

  return createPortal(
    <div ref={motion.root} className="fixed inset-0 z-50 flex flex-col justify-end overscroll-none">
      <div ref={motion.scrim} aria-hidden className="absolute inset-0 bg-black/55 backdrop-blur-[6px]" onMouseDown={() => close()} />
      <div
        ref={motion.sheet}
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        tabIndex={-1}
        className="relative flex max-h-[calc(100dvh-32px-env(safe-area-inset-top))] flex-col rounded-t-[20px] bg-surface pb-[env(safe-area-inset-bottom)] outline-none will-change-transform"
        {...motion.pointer}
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
        <div data-sheet-scroll className={cx('flex min-h-0 flex-col overflow-y-auto overscroll-none', panelHead ? 'px-5 pb-5' : 'px-5 py-3')}>
          {children(close)}
        </div>
      </div>
    </div>,
    document.body,
  );
}
