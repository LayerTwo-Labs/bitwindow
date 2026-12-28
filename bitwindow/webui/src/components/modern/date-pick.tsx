'use client';

import { type ReactNode, useRef } from 'react';

/** The browser date picker for a menu item: a hidden date input to render, and open to show its picker. */
export function useDatePicker({
  label,
  value,
  min,
  max,
  onChange,
}: {
  label: string;
  /** The day as "2026-12-18", or "" for none. */
  value: string;
  min?: string;
  max?: string;
  onChange: (day: string) => void;
}): { open: () => void; input: ReactNode } {
  const ref = useRef<HTMLInputElement>(null);
  const input = (
    <input
      ref={ref}
      type="date"
      aria-label={label}
      value={value}
      min={min}
      max={max}
      onChange={(e) => onChange(e.target.value)}
      className="sr-only"
    />
  );
  const open = () => {
    const el = ref.current;
    if (!el) {
      return;
    }
    if (typeof el.showPicker === 'function') {
      el.showPicker();
    } else {
      el.focus();
    }
  };
  return { open, input };
}
