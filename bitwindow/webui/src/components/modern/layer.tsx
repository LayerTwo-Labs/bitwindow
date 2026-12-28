'use client';

import type { ReactNode } from 'react';
import { InSheet, Scrim } from '@/components/modern/page';

/** A Step over the whole window, for a step that opens from any page. */
export function StepLayer({ children }: { children: ReactNode }) {
  return (
    <div role="presentation" className="fixed inset-0 z-50 flex flex-col overflow-y-auto bg-canvas p-4 max-sm:p-0">
      {children}
    </div>
  );
}

/** A Panel at the right of the window, over the page, for a panel that opens from any page. */
export function PanelLayer({ children }: { children: ReactNode }) {
  return (
    <>
      <Scrim />
      <aside
        aria-label="Panel"
        className="fixed inset-x-0 bottom-0 z-50 flex max-h-[calc(100dvh-32px)] flex-col sm:inset-x-auto sm:top-4 sm:right-4 sm:bottom-4 sm:w-[clamp(384px,calc((100%-16px)/3),480px)]"
      >
        <InSheet>{children}</InSheet>
      </aside>
    </>
  );
}
