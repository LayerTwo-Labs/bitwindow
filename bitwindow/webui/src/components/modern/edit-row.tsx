'use client';

import { useId, useRef, useState } from 'react';

/** A grey label with a value at the right that a tap opens as a field, such as a fee. */
export function EditRow({
  label,
  value,
  onChange,
  shown,
  placeholder = '0',
}: {
  label: string;
  value: string;
  onChange: (value: string) => void;
  /** The value while nobody edits it. Null keeps the field open. */
  shown: string | null;
  placeholder?: string;
}) {
  const id = useId();
  const input = useRef<HTMLInputElement>(null);
  const [editing, setEditing] = useState(false);
  const open = editing || shown === null;
  return (
    <div className="flex items-center gap-4 py-2 text-[16px] leading-[1.25]">
      <label htmlFor={id} className="shrink-0 text-ink-2">
        {label}
      </label>
      {open ? (
        <input
          id={id}
          ref={input}
          value={value}
          placeholder={placeholder}
          inputMode="decimal"
          autoComplete="off"
          spellCheck={false}
          onChange={(e) => onChange(e.target.value.replace(',', '.'))}
          onBlur={() => setEditing(false)}
          className="min-w-0 flex-1 bg-transparent text-right text-ink outline-none placeholder:text-ink-2"
        />
      ) : (
        <button
          type="button"
          aria-label={`Edit ${label}`}
          onClick={() => {
            setEditing(true);
            requestAnimationFrame(() => input.current?.focus());
          }}
          className="min-w-0 flex-1 truncate rounded-[6px] text-right hover:bg-ink/[0.03]"
        >
          {shown}
        </button>
      )}
    </div>
  );
}
