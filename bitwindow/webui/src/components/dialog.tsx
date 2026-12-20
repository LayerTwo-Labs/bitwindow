'use client';

import { type KeyboardEvent, type ReactNode, useEffect, useId, useRef } from 'react';
import { createPortal } from 'react-dom';
import { CloseButton, cx } from '@/components/ui';

const focusable =
  'button:not([disabled]), input:not([disabled]), textarea:not([disabled]), select:not([disabled]), [href], [tabindex]:not([tabindex="-1"])';

/** A modal form. It keeps the focus inside, and closes on Escape and on the backdrop. */
export function Dialog({
  title,
  subtitle,
  headerStart,
  headerEnd,
  onClose,
  onSubmit,
  closable = true,
  className,
  children,
}: {
  title: string;
  subtitle?: string;
  headerStart?: ReactNode;
  headerEnd?: ReactNode;
  onClose: () => void;
  onSubmit: () => void;
  closable?: boolean;
  className?: string;
  children: ReactNode;
}) {
  const titleId = useId();
  const dialog = useRef<HTMLFormElement>(null);

  useEffect(() => {
    const previous = document.activeElement as HTMLElement | null;
    if (!dialog.current?.contains(previous)) {
      dialog.current?.focus();
    }
    return () => previous?.focus();
  }, []);

  const close = () => {
    if (closable) {
      onClose();
    }
  };

  const keyDown = (e: KeyboardEvent) => {
    e.stopPropagation();
    if (e.key === 'Escape') {
      close();
      return;
    }
    if (e.key !== 'Tab' || !dialog.current) {
      return;
    }
    const items = Array.from(dialog.current.querySelectorAll<HTMLElement>(focusable));
    const first = items[0];
    const last = items[items.length - 1];
    if (e.shiftKey && (document.activeElement === first || document.activeElement === dialog.current)) {
      e.preventDefault();
      last.focus();
    } else if (!e.shiftKey && document.activeElement === last) {
      e.preventDefault();
      first.focus();
    }
  };

  return createPortal(
    <div
      className="fixed inset-0 z-50 flex items-center justify-center overflow-y-auto bg-scrim/30 py-4"
      onMouseDown={(e) => e.target === e.currentTarget && close()}
    >
      <form
        ref={dialog}
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        tabIndex={-1}
        className={cx(
          'm-auto flex max-h-full max-w-[calc(100vw-32px)] flex-col gap-4 overflow-y-auto rounded-card border border-line bg-surface p-[17px] outline-none',
          className ?? 'w-[560px]',
        )}
        onKeyDown={keyDown}
        onSubmit={(e) => {
          e.preventDefault();
          e.stopPropagation();
          onSubmit();
        }}
      >
        <div className="flex items-center gap-2">
          {headerStart}
          <div className="flex min-w-0 flex-1 flex-col gap-0.5">
            <h2 id={titleId} className="truncate text-[16px] font-semibold">
              {title}
            </h2>
            {subtitle && <p className="text-[13px] text-ink-2">{subtitle}</p>}
          </div>
          {headerEnd}
          {closable && <CloseButton onClick={onClose} />}
        </div>
        {children}
      </form>
    </div>,
    document.body,
  );
}
