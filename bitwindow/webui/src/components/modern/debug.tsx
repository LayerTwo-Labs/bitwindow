'use client';

import { Icon, type ModernIconName } from '@/components/modern/icon';
import { Card, FactRow, Row, type Tap } from '@/components/modern/parts';
import { StatusDot } from '@/components/ui';
import type { DebugSection } from '@/lib/debug';
import type { Tone } from '@/lib/l1';

/** A card of the values of a section: a grey label with its value at the right. */
export function DebugCard({ section }: { section: DebugSection }) {
  return (
    <Card title={section.title}>
      {section.rows.map(([label, value]) => (
        <div key={label} className="flex items-start gap-4 py-2 text-[16px] leading-[1.25]">
          <span className="shrink-0 text-ink-2">{label}</span>
          <span className="line-clamp-4 min-w-0 flex-1 text-right break-words">{value}</span>
        </div>
      ))}
    </Card>
  );
}

/** A row with a state and its dot at the right. A row with onClick also has a chevron. */
export function StateRow({
  icon,
  title,
  subtitle,
  state,
  tone,
  onClick,
}: {
  icon: ModernIconName;
  title: string;
  subtitle?: string;
  state: string;
  tone: Tone;
  onClick?: Tap;
}) {
  const label = (
    <span className="flex shrink-0 items-center gap-1.5 text-[16px]">
      <StatusDot tone={tone} />
      {state}
    </span>
  );
  if (!onClick) {
    return <FactRow icon={icon} title={title} subtitle={subtitle} trailing={label} />;
  }
  return (
    <Row
      icon={icon}
      title={title}
      subtitle={subtitle}
      onClick={onClick}
      trailing={
        <span className="flex shrink-0 items-center gap-3">
          {label}
          <Icon name="chevronRight" size={14} className="shrink-0 text-ink-2" />
        </span>
      }
    />
  );
}
