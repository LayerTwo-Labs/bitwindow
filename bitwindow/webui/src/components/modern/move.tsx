'use client';

import type { ReactNode } from 'react';
import { Icon, type ModernIconName } from '@/components/modern/icon';
import type { MenuItem } from '@/components/modern/page';
import { cx, Menu } from '@/components/ui';

/** One end of a move: a chain and its balance. A menu gives the other choices for this end. */
export function MoveEnd({
  icon,
  iconClassName,
  title,
  subtitle,
  menu,
}: {
  icon: ModernIconName;
  /** Tints the icon, such as in the colour of a sidechain. */
  iconClassName?: string;
  title: string;
  subtitle: string;
  /** Null leaves out the chevron. */
  menu: MenuItem[] | null;
}) {
  const body = (onClick?: () => void) => (
    <button
      type="button"
      disabled={!onClick}
      onClick={onClick}
      className="flex w-full items-center gap-3 rounded-[16px] bg-canvas p-3 text-left enabled:hover:brightness-[0.98]"
    >
      <span className="flex size-11 shrink-0 items-center justify-center rounded-full bg-surface">
        <Icon name={icon} size={18} className={iconClassName || 'text-ink'} />
      </span>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="truncate text-[16px] leading-[1.25]">{title}</span>
        <span className="truncate text-[14px] leading-[1.25] text-ink-2">{subtitle}</span>
      </span>
      {onClick && <Icon name="chevronRight" size={14} className="shrink-0 text-ink-2" />}
    </button>
  );
  return menu ? (
    <Menu items={menu} align="left" large={menu.some((item) => item.icon !== undefined)} trigger={(toggle) => body(toggle)} />
  ) : (
    body()
  );
}

/** Two ends of a move, under each other, with a round button between them that turns the direction. */
export function MoveEnds({ first, second, onTurn }: { first: ReactNode; second: ReactNode; onTurn: (() => void) | null }) {
  return (
    <div className="relative flex flex-col gap-2">
      {first}
      {second}
      {onTurn && (
        <button
          type="button"
          aria-label="Change Direction"
          onClick={onTurn}
          className="absolute top-1/2 left-1/2 flex size-10 -translate-x-1/2 -translate-y-1/2 items-center justify-center rounded-full bg-surface hover:brightness-95"
        >
          <Icon name="arrowRightLeft" size={16} className="rotate-90" />
        </button>
      )}
    </div>
  );
}

/** One way to move, such as fast or slow. The selected one has a fill and a check. */
export function SpeedCard({
  title,
  time,
  detail,
  selected,
  onClick,
}: {
  title: string;
  time: string;
  detail: string;
  selected: boolean;
  /** Null dims the card. */
  onClick: (() => void) | null;
}) {
  return (
    <button
      type="button"
      aria-pressed={selected}
      disabled={!onClick}
      onClick={onClick ?? undefined}
      className={cx(
        'flex min-w-0 flex-1 flex-col gap-0.5 rounded-[16px] border px-3 py-3.5 text-left',
        selected ? 'border-canvas bg-canvas' : 'border-line',
        !onClick && 'opacity-45',
      )}
    >
      <span className="flex items-center">
        <span className="min-w-0 flex-1 truncate text-[16px] leading-[1.25] font-medium">{title}</span>
        <span className="flex size-4 items-center justify-center">{selected && <Icon name="check" size={16} />}</span>
      </span>
      <span className="line-clamp-2 text-[14px] leading-[1.25]">{time}</span>
      <span className="truncate text-[14px] leading-[1.25] text-ink-2">{detail}</span>
    </button>
  );
}
