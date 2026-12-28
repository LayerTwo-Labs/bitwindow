import { type ModernIconName, modernIconPaths } from '@/components/modern/icon-paths';

export type { ModernIconName };

/** A sail_ui icon by its Flutter name, in the text colour. */
export function Icon({ name, size = 16, className }: { name: ModernIconName; size?: number; className?: string }) {
  const icon = modernIconPaths[name];
  return (
    <svg width={size} height={size} viewBox={icon.viewBox} fill="currentColor" aria-hidden="true" className={className}>
      <path d={icon.d} />
    </svg>
  );
}
