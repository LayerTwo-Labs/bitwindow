'use client';

import { Field, FieldButton } from '@/components/modern/field';
import { Link } from '@/components/modern/parts';

/** One field for each option label, so that a label can hold a comma. Two or fewer labels have no remove button. */
export function OptionFields({
  labels,
  onChange,
  onAdd,
  onRemove,
}: {
  labels: readonly string[];
  onChange: (index: number, label: string) => void;
  onAdd: () => void;
  onRemove: (index: number) => void;
}) {
  return (
    <div className="flex flex-col items-stretch gap-2">
      {labels.map((label, i) => (
        <Field
          // biome-ignore lint/suspicious/noArrayIndexKey: a label has no id; its place in the list is its identity.
          key={i}
          value={label}
          onChange={(text) => onChange(i, text)}
          placeholder={`Option ${i + 1}`}
          trailing={labels.length <= 2 ? undefined : <FieldButton icon="x" label="Remove Option" onClick={() => onRemove(i)} />}
        />
      ))}
      <div className="self-start">
        <Link label="Add Option" onClick={onAdd} />
      </div>
    </div>
  );
}
