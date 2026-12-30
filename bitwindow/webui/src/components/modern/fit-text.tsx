'use client';

import { useLayoutEffect, useRef, useState } from 'react';
import { cx } from '@/components/ui';

/** One line of text. A line wider than its box shrinks to fit, so that the whole text shows. The size comes from the --fit CSS variable. */
export function FitText({ text, className, center = false }: { text: string; className: string; center?: boolean }) {
  const box = useRef<HTMLDivElement>(null);
  const line = useRef<HTMLSpanElement>(null);
  const scaleRef = useRef(1);
  const [scale, setScale] = useState(1);
  useLayoutEffect(() => {
    const boxEl = box.current;
    const lineEl = line.current;
    if (!boxEl || !lineEl) {
      return;
    }
    const measure = () => {
      const natural = lineEl.scrollWidth / scaleRef.current;
      const next = natural > 0 ? Math.min(1, boxEl.clientWidth / natural) : 1;
      scaleRef.current = next;
      setScale(next);
    };
    measure();
    const seen = new ResizeObserver(measure);
    seen.observe(boxEl);
    seen.observe(lineEl);
    return () => seen.disconnect();
  }, []);
  return (
    <div ref={box} className={cx('flex w-full overflow-hidden', center && 'justify-center')}>
      <span ref={line} className={cx('inline-block leading-[1.25] whitespace-nowrap', className)} style={{ fontSize: `calc(var(--fit) * ${scale})` }}>
        {text}
      </span>
    </div>
  );
}
