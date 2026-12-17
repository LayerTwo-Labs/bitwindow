'use client';

import { useSyncExternalStore } from 'react';

const query = '(max-width: 639px)';

function subscribe(change: () => void): () => void {
  const list = window.matchMedia(query);
  list.addEventListener('change', change);
  return () => list.removeEventListener('change', change);
}

/** True at phone width. */
export function usePhone(): boolean {
  return useSyncExternalStore(
    subscribe,
    () => window.matchMedia(query).matches,
    () => false,
  );
}
