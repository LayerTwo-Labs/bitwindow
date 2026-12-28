'use client';

/** A slider over steps 0 to max, like SailSlider: an accent track up to a round thumb, a grey track after it. */
export function Slider({
  label,
  value,
  max,
  onChange,
}: {
  /** The accessible name. */
  label: string;
  /** The selected step. */
  value: number;
  /** The last step. */
  max: number;
  /** Null dims the slider. */
  onChange: ((value: number) => void) | null;
}) {
  const part = max <= 0 ? 0 : Math.min(Math.max(value / max, 0), 1);
  return (
    <div className={onChange ? 'relative h-5' : 'relative h-5 opacity-45'}>
      <div className="absolute inset-x-2.5 top-1/2 h-1 -translate-y-1/2 rounded-full bg-line">
        <div className="h-full rounded-full bg-accent" style={{ width: `${part * 100}%` }} />
      </div>
      <div className="pointer-events-none absolute inset-x-2.5 top-0 bottom-0">
        <span
          className="absolute top-0 size-5 -translate-x-1/2 rounded-full border-2 border-accent bg-surface"
          style={{ left: `${part * 100}%` }}
        />
      </div>
      <input
        type="range"
        aria-label={label}
        min={0}
        max={max}
        step={1}
        value={value}
        disabled={!onChange}
        onChange={(e) => onChange?.(Number(e.target.value))}
        className="absolute inset-0 h-full w-full cursor-pointer opacity-0 disabled:cursor-default"
      />
    </div>
  );
}
