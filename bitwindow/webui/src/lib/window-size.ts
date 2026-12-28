'use client';

import { useSyncExternalStore } from 'react';

function subscribe(change: () => void): () => void {
  window.addEventListener('resize', change);
  return () => window.removeEventListener('resize', change);
}

/** The width and the height of the browser window, in px. */
export function useWindowSize(): { width: number; height: number } {
  const text = useSyncExternalStore(
    subscribe,
    () => `${window.innerWidth}x${window.innerHeight}`,
    () => '0x0',
  );
  const [width, height] = text.split('x').map(Number);
  return { width, height };
}
