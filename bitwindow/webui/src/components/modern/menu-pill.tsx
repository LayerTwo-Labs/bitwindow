'use client';

import { Icon } from '@/components/modern/icon';
import type { MenuItem } from '@/components/modern/page';
import { Menu } from '@/components/ui';

/** A pill on the page that opens a menu, such as "All Chains". With onClear set, a tap clears the choice. */
export function MenuPill({ label, items, onClear }: { label: string; items: MenuItem[]; onClear: (() => void) | null }) {
  const pill = (onClick: () => void) => (
    <button
      type="button"
      aria-label={onClear ? `Clear ${label}` : label}
      onClick={onClick}
      className="inline-flex h-11 shrink-0 items-center gap-2.5 rounded-[22px] bg-surface px-[18px] text-[16px] hover:brightness-95 dark:hover:brightness-125"
    >
      {label}
      <Icon name={onClear ? 'x' : 'chevronDown'} size={12} />
    </button>
  );
  return onClear ? pill(onClear) : <Menu items={items} trigger={(toggle) => pill(toggle)} />;
}
