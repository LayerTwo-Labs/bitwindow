'use client';

import { type RefObject, useEffect, useRef, useState } from 'react';

/** The width at which Columns shows its right column. */
export const twoColumnWidth = 820;

/** A ref for an element, and true while that element is at least min pixels wide. */
export function useWide<T extends HTMLElement>(min = twoColumnWidth): [RefObject<T | null>, boolean] {
  const ref = useRef<T>(null);
  const [wide, setWide] = useState(false);
  useEffect(() => {
    const el = ref.current;
    if (!el) {
      return;
    }
    const measure = () => setWide(el.getBoundingClientRect().width >= min);
    measure();
    const seen = new ResizeObserver(measure);
    seen.observe(el);
    return () => seen.disconnect();
  }, [min]);
  return [ref, wide];
}
