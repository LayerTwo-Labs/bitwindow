'use client';

import { useEffect, useSyncExternalStore } from 'react';

let locked = false;
const listeners = new Set<() => void>();

function set(next: boolean) {
  if (locked === next) return;
  locked = next;
  for (const l of listeners) l();
}

function subscribe(change: () => void): () => void {
  listeners.add(change);
  return () => listeners.delete(change);
}

/** True while a page holds the side nav, the top bar and the phone bars, as the Home editor does. */
export function useShellLocked(): boolean {
  return useSyncExternalStore(
    subscribe,
    () => locked,
    () => false,
  );
}

/** Holds the shell while hold is true and the caller shows. */
export function useLockShell(hold: boolean) {
  useEffect(() => {
    set(hold);
    return () => set(false);
  }, [hold]);
}
