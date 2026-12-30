'use client';

import { type ReactNode, useRef } from 'react';

/** The browser file picker: a hidden input to render, and open to show it. onFile gets the picked file. */
export function useFilePicker(
  onFile: (file: File) => void,
  label = 'File',
  accept?: string,
): { open: () => void; input: ReactNode } {
  const ref = useRef<HTMLInputElement>(null);
  const input = (
    <input
      ref={ref}
      type="file"
      accept={accept}
      aria-label={label}
      className="hidden"
      tabIndex={-1}
      onChange={(e) => {
        const file = e.target.files?.[0];
        e.target.value = '';
        if (file) {
          onFile(file);
        }
      }}
    />
  );
  return { open: () => ref.current?.click(), input };
}
