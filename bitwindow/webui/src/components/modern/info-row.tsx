import { Icon } from '@/components/modern/icon';

/** A grey label with an info icon and a value at the right. A tap opens the explanation. */
export function InfoRow({ label, value, onClick }: { label: string; value: string; onClick: () => void }) {
  return (
    <button
      type="button"
      onClick={onClick}
      className="flex w-full items-center rounded-[6px] py-2 text-left text-[16px] leading-[1.25] hover:bg-ink/[0.03]"
    >
      <span className="text-ink-2">{label}</span>
      <Icon name="info" size={14} className="ml-1.5 shrink-0 text-ink-2" />
      <span className="ml-4 min-w-0 flex-1 text-right">{value}</span>
    </button>
  );
}
