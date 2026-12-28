'use client';

import { useRef } from 'react';
import type { ModernIconName } from '@/components/modern/icon';
import { Row } from '@/components/modern/parts';

/** A row that opens the file picker of the browser and gives the text of the file. */
export function FileRow({
  icon,
  title,
  subtitle,
  accept,
  onFile,
  onError,
  disabled = false,
}: {
  icon: ModernIconName;
  title: string;
  subtitle?: string;
  accept: string;
  onFile: (file: { name: string; text: string }) => void;
  /** Gets the reason when the file cannot be read. */
  onError: (message: string) => void;
  disabled?: boolean;
}) {
  const input = useRef<HTMLInputElement>(null);
  const read = async (file: File) => {
    try {
      onFile({ name: file.name, text: await file.text() });
    } catch (e) {
      onError(`Could not read the file: ${e instanceof Error ? e.message : String(e)}`);
    }
  };
  return (
    <>
      <input
        ref={input}
        type="file"
        accept={accept}
        className="hidden"
        aria-label={title}
        onChange={(e) => {
          const file = e.target.files?.[0];
          e.target.value = '';
          if (file) {
            void read(file);
          }
        }}
      />
      <Row icon={icon} title={title} subtitle={subtitle} onClick={disabled ? null : () => input.current?.click()} />
    </>
  );
}
