'use client';

import { useEffect, useRef, useSyncExternalStore } from 'react';

/** A page part that takes over the phone back bar: its back action and its title. A null title keeps the page title, a null back the default back. */
export type PhoneBack = { title: string | null; back: (() => void) | null; disabled?: boolean };

let stack: PhoneBack[] = [];
const listeners = new Set<() => void>();

function emit() {
  for (const l of listeners) {
    l();
  }
}

/** Puts an entry on top of the back bar stack. The returned function takes it off again. */
export function pushPhoneBack(entry: PhoneBack): () => void {
  stack = [...stack, entry];
  emit();
  return () => {
    stack = stack.filter((e) => e !== entry);
    emit();
  };
}

function subscribe(change: () => void): () => void {
  listeners.add(change);
  return () => listeners.delete(change);
}

/** The top entry of the back bar stack, or null. */
export function usePhoneBackTop(): PhoneBack | null {
  return useSyncExternalStore(
    subscribe,
    () => stack[stack.length - 1] ?? null,
    () => null,
  );
}

/** While on, the phone back bar runs back and shows title in place of its own. */
export function usePhoneBack(on: boolean, title: string | null, back: (() => void) | null, disabled = false) {
  const latest = useRef(back);
  latest.current = back;
  useEffect(() => {
    if (!on) {
      return;
    }
    const custom = latest.current !== null;
    return pushPhoneBack({ title, back: custom ? () => latest.current?.() : null, disabled });
  }, [on, title, disabled]);
}
