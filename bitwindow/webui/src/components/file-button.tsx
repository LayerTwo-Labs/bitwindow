'use client';

import { type ChangeEvent, type ReactNode, useRef } from 'react';
import { Button } from '@/components/ui';

/** A file that the user picked. */
export type PickedFile = { name: string; text: string };

async function readFile(e: ChangeEvent<HTMLInputElement>): Promise<PickedFile | null> {
  const file = e.target.files?.[0];
  e.target.value = '';
  return file ? { name: file.name, text: await file.text() } : null;
}

/** A hidden file input, and the function that opens its browser file picker. */
export function useFilePicker(
  label: string,
  accept: string,
  onFile: (file: PickedFile) => void,
  onError: (err: unknown) => void,
): { input: ReactNode; open: () => void } {
  const ref = useRef<HTMLInputElement>(null);
  const input = (
    <input
      ref={ref}
      type="file"
      accept={accept}
      className="hidden"
      aria-label={label}
      onChange={(e) =>
        void readFile(e).then((file) => {
          if (file) {
            onFile(file);
          }
        }, onError)
      }
    />
  );
  return { input, open: () => ref.current?.click() };
}

/** A button that opens the browser file picker. */
export function FileButton({
  label,
  accept,
  variant = 'secondary',
  disabled,
  className,
  onFile,
}: {
  label: string;
  accept: string;
  variant?: 'primary' | 'secondary' | 'ghost';
  disabled?: boolean;
  className?: string;
  onFile: (file: PickedFile) => void;
}) {
  const input = useRef<HTMLInputElement>(null);
  return (
    <>
      <input
        ref={input}
        type="file"
        accept={accept}
        className="hidden"
        aria-label={label}
        onChange={(e) =>
          void readFile(e).then((file) => {
            if (file) {
              onFile(file);
            }
          })
        }
      />
      <Button variant={variant} disabled={disabled} className={className} onClick={() => input.current?.click()}>
        {label}
      </Button>
    </>
  );
}
