'use client';

import type { ReactNode } from 'react';
import { InSheet, Scrim } from '@/components/modern/page';
import { DoneMark, FormError, RoundButton } from '@/components/modern/parts';
import { cx } from '@/components/ui';

/** One step of a setup: a card in the middle of the page, or the whole screen of a phone, with its buttons at the foot. A panel opens at its right. */
export function Step({
  title,
  text,
  done = false,
  onBack,
  actions,
  busy = false,
  error,
  buttons,
  panel,
  children,
}: {
  title: string;
  /** Shows under the title. */
  text?: ReactNode;
  /** Shows a green check over the title. */
  done?: boolean;
  /** Undefined leaves out the back button. */
  onBack?: () => void;
  /** Round buttons at the right of the back button. */
  actions?: ReactNode;
  /** An action runs: the step takes no input. */
  busy?: boolean;
  /** Shows above the buttons. */
  error?: string | null;
  buttons?: ReactNode;
  /** A panel that asks something, at the right of the card. */
  panel?: ReactNode;
  children?: ReactNode;
}) {
  const foot = buttons !== undefined || error;
  return (
    <div className="@container flex min-h-0 flex-1 items-start gap-4 max-sm:fixed max-sm:inset-0 max-sm:z-30 max-sm:bg-surface max-sm:pt-[env(safe-area-inset-top)] max-sm:pb-[env(safe-area-inset-bottom)]">
      <div className="flex min-h-full min-w-0 flex-1 items-center justify-center max-sm:h-full sm:py-4">
        <section
          aria-label={title}
          className="flex w-full max-w-[480px] flex-col overflow-hidden rounded-[20px] bg-surface max-sm:h-full max-sm:max-w-none max-sm:rounded-none sm:max-h-[calc(100dvh-100px)]"
        >
          {onBack || actions ? (
            <div className="flex shrink-0 items-center gap-2 px-5 pt-2 sm:px-6 sm:pt-6">
              {onBack && <RoundButton icon="arrowLeft" label="Back" onCard onClick={busy ? null : onBack} />}
              <span className="flex-1" />
              {actions}
            </div>
          ) : (
            <div className="h-3 sm:h-4" />
          )}
          <div
            inert={busy}
            className={cx(
              'min-h-0 overflow-y-auto px-5 pt-2 sm:px-6',
              foot ? 'pb-2' : 'pb-5 sm:pb-6',
              busy && 'pointer-events-none',
            )}
          >
            {done && (
              <div className="pt-4 pb-5">
                <DoneMark />
              </div>
            )}
            <h1 className="line-clamp-3 text-[28px] leading-[1.25] break-words">{title}</h1>
            {text && <div className="mt-2 text-[14px] leading-[1.25] break-words text-ink-2">{text}</div>}
            <div className="mt-4 flex flex-col">{children}</div>
          </div>
          {foot && (
            <div className="mt-auto flex shrink-0 flex-col gap-2 px-5 pt-3 pb-5 sm:px-6 sm:pb-6">
              <FormError error={error} />
              {buttons}
            </div>
          )}
        </section>
      </div>
      {panel && (
        <>
          <Scrim />
          <aside
            aria-label="Panel"
            className="fixed inset-x-0 bottom-0 z-50 flex max-h-[calc(100dvh-32px)] flex-col sm:inset-x-auto sm:top-4 sm:right-4 sm:bottom-4 sm:w-[384px] @min-[820px]:sticky @min-[820px]:inset-auto @min-[820px]:top-0 @min-[820px]:z-auto @min-[820px]:max-h-[calc(100dvh-100px)] @min-[820px]:w-[clamp(384px,calc((100%-16px)/3),480px)] @min-[820px]:shrink-0"
          >
            <InSheet>{panel}</InSheet>
          </aside>
        </>
      )}
    </div>
  );
}
