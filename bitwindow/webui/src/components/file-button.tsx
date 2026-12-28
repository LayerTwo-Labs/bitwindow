'use client';

import { type ChangeEvent, useRef } from 'react';
import { Button } from '@/components/ui';

type PickedFile = { name: string; text: string };

async function readFile(e: ChangeEvent<HTMLInputElement>): Promise<PickedFile | null> {
  const file = e.target.files?.[0];
  e.target.value = '';
  return file ? { name: file.name, text: await file.text() } : null;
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
