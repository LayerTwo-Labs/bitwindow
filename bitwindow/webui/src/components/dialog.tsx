'use client';

import { useEffect, useId, useRef, type KeyboardEvent, type ReactNode } from 'react';
import { CloseButton } from '@/components/ui';

const focusable = 'button:not([disabled]), input:not([disabled]), [href], [tabindex]:not([tabindex="-1"])';

/** A modal form. It keeps the focus inside, and closes on Escape and on the backdrop. */
export function Dialog({
  title,
  onClose,
  onSubmit,
  closable = true,
  children,
}: {
  title: string;
  onClose: () => void;
  onSubmit: () => void;
  closable?: boolean;
  children: ReactNode;
}) {
  const titleId = useId();
  const dialog = useRef<HTMLFormElement>(null);

  useEffect(() => {
    const previous = document.activeElement as HTMLElement | null;
    return () => previous?.focus();
  }, []);

  const close = () => {
    if (closable) {
      onClose();
    }
  };

  const keyDown = (e: KeyboardEvent) => {
    if (e.key === 'Escape') {
      e.stopPropagation();
      close();
      return;
    }
    if (e.key !== 'Tab' || !dialog.current) {
      return;
    }
    const items = Array.from(dialog.current.querySelectorAll<HTMLElement>(focusable));
    const first = items[0];
    const last = items[items.length - 1];
    if (e.shiftKey && document.activeElement === first) {
      e.preventDefault();
      last.focus();
    } else if (!e.shiftKey && document.activeElement === last) {
      e.preventDefault();
      first.focus();
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center overflow-y-auto bg-ink/30 py-4"
      onMouseDown={(e) => e.target === e.currentTarget && close()}
    >
      <form
        ref={dialog}
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        className="m-auto flex max-h-full w-[560px] max-w-[calc(100vw-32px)] flex-col gap-4 overflow-y-auto rounded-card border border-line bg-surface p-[17px]"
        onKeyDown={keyDown}
        onSubmit={(e) => {
          e.preventDefault();
          onSubmit();
        }}
      >
        <div className="flex items-center gap-2">
          <h2 id={titleId} className="min-w-0 flex-1 truncate text-[16px] font-semibold">
            {title}
          </h2>
          {closable && <CloseButton onClick={onClose} />}
        </div>
        {children}
      </form>
    </div>
  );
}
