'use client';

import { Children, createContext, isValidElement, type ReactNode, useContext } from 'react';
import { FitText } from '@/components/modern/fit-text';
import { Icon, type ModernIconName } from '@/components/modern/icon';
import { cx } from '@/components/ui';
import { shortId } from '@/lib/format';

/** A tap handler of a Modern control. Null dims the control. */
export type Tap = (() => void) | null | undefined;

/** The title of a card, with an optional link or value at the right. */
export function CardHead({ title, trailing }: { title: string; trailing?: ReactNode }) {
  return (
    <div className="flex min-h-[22px] items-center gap-3">
      <h2 className="min-w-0 flex-1 truncate text-[18px] leading-[1.25] font-medium">{title}</h2>
      {trailing}
    </div>
  );
}

/** A card with an optional title. */
export function Card({
  title,
  trailing,
  flush = false,
  className,
  children,
}: {
  title?: string;
  trailing?: ReactNode;
  /** No padding, for a card that lays out its own rows. */
  flush?: boolean;
  className?: string;
  children?: ReactNode;
}) {
  return (
    <section className={cx('rounded-[20px] bg-surface', !flush && 'p-5', className)}>
      {title !== undefined && (
        <div className="mb-2">
          <CardHead title={title} trailing={trailing} />
        </div>
      )}
      {children}
    </section>
  );
}

/** A round button with an icon. */
export function RoundButton({
  icon,
  label,
  onClick,
  size = 44,
  iconSize = 18,
  onCard = false,
  tone,
}: {
  icon: ModernIconName;
  label: string;
  onClick: Tap;
  size?: number;
  iconSize?: number;
  /** Fills the circle with the page colour, for a button on a card. */
  onCard?: boolean;
  /** Fills the circle with the accent colour for a button that is on, or with the ink colour for the main action. */
  tone?: 'accent' | 'ink';
}) {
  return (
    <button
      type="button"
      aria-label={label}
      title={label}
      disabled={!onClick}
      onClick={onClick ?? undefined}
      style={{ width: size, height: size }}
      className={cx(
        'flex shrink-0 items-center justify-center rounded-full enabled:hover:brightness-95 disabled:opacity-45 dark:enabled:hover:brightness-125',
        tone === 'accent' ? 'bg-accent text-white' : tone === 'ink' ? 'bg-ink text-surface' : cx('text-ink', onCard ? 'bg-canvas' : 'bg-surface'),
      )}
    >
      <Icon name={icon} size={iconSize} />
    </button>
  );
}

/** The icon of a row in a circle. */
export function IconCircle({
  icon,
  accent = false,
  negative = false,
  positive = false,
  size = 44,
  marked = false,
  className,
}: {
  icon: ModernIconName;
  /** Fills the circle with the accent colour, for a row that waits. */
  accent?: boolean;
  /** Fills the circle with the negative colour, for a row that failed. */
  negative?: boolean;
  /** Fills the circle with the positive colour, for a row that succeeded. */
  positive?: boolean;
  size?: number;
  /** Puts a check badge on the bottom right, for a row of the wallet. */
  marked?: boolean;
  className?: string;
}) {
  return (
    <span
      style={{ width: size, height: size }}
      className={cx(
        'relative flex shrink-0 items-center justify-center rounded-full',
        accent ? 'bg-accent text-white' : negative ? 'bg-negative text-white' : positive ? 'bg-positive text-white' : 'bg-canvas text-ink',
        className,
      )}
    >
      <Icon name={icon} size={Math.round(size * 0.41)} />
      {marked && (
        <span
          role="img"
          aria-label="Yours"
          style={{ left: size - 16, top: size - 16 }}
          className="absolute flex size-[18px] items-center justify-center rounded-full border-2 border-surface bg-tint-thunder text-white"
        >
          <svg width={10} height={10} viewBox="0 0 10 10" fill="none" aria-hidden="true">
            <path d="M2 5.2 4.2 7.4 8 3" stroke="currentColor" strokeWidth={1.6} strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        </span>
      )}
    </span>
  );
}

function Chevron() {
  return <Icon name="chevronRight" size={14} className="shrink-0 text-ink-2" />;
}

type AmountProps = { value: string; detail?: string; className?: string };

/** The end of a row: a value over a grey line. */
export function Amount({ value, detail, className }: AmountProps) {
  return (
    <div className="flex min-w-0 shrink-0 flex-col items-end text-right">
      <div className={cx('text-[16px] leading-[1.25] whitespace-nowrap', className)}>{value}</div>
      {detail && <div className="text-[14px] leading-[1.25] whitespace-nowrap text-ink-2">{detail}</div>}
    </div>
  );
}

const clamp = { 1: 'line-clamp-1', 2: 'line-clamp-2', 3: 'line-clamp-3', 4: 'line-clamp-4', 6: 'line-clamp-6', all: '' } as const;
export type Lines = keyof typeof clamp;

/** A list row: an icon in a circle, a title, an optional second line, and a chevron. */
export function Row({
  icon,
  leading,
  accent = false,
  title,
  titleClassName,
  titleLines = 2,
  subtitle,
  subtitleLines = 2,
  trailing,
  chevron,
  onClick,
  dim = true,
  label,
  alignTop = false,
}: {
  /** Null, with no leading, starts the row with its title. */
  icon?: ModernIconName;
  /** Shows in place of the icon. */
  leading?: ReactNode;
  accent?: boolean;
  title: ReactNode;
  titleClassName?: string;
  titleLines?: Lines;
  subtitle?: ReactNode;
  subtitleLines?: Lines;
  /** Shows in place of the chevron. */
  trailing?: ReactNode;
  /** Shows the chevron also after trailing. */
  chevron?: boolean;
  /** Null dims the row, unless dim is false. */
  onClick: Tap;
  dim?: boolean;
  /** The accessible name, where the title is not text. */
  label?: string;
  /** Puts the leading and the chevron at the top, for a title of many lines. */
  alignTop?: boolean;
}) {
  const lead = leading ?? (icon ? <IconCircle icon={icon} accent={accent} /> : null);
  const hasSubtitle = subtitle !== undefined && subtitle !== '' && subtitle !== null;
  const titleText = <div className={cx('text-[16px] leading-[1.25] break-words', clamp[titleLines], titleClassName)}>{title}</div>;
  const subtitleText = hasSubtitle && (
    <div className={cx('text-[14px] leading-[1.25] break-words text-ink-2', clamp[subtitleLines])}>{subtitle}</div>
  );
  // Each line of an amount shares its line with the text, so that a long second line keeps its room.
  const amount = isValidElement<AmountProps>(trailing) && trailing.type === Amount ? trailing.props : null;
  const split = amount !== null && hasSubtitle && !!amount.detail;
  const body = (
    <>
      {lead}
      {split ? (
        <div className="flex min-w-0 flex-1 flex-col text-left">
          <div className="flex items-end gap-3">
            <div className="min-w-0 flex-1">{titleText}</div>
            <div className={cx('shrink-0 text-[16px] leading-[1.25] whitespace-nowrap', amount.className)}>{amount.value}</div>
          </div>
          <div className="flex items-center gap-3">
            <div className="min-w-0 flex-1">{subtitleText}</div>
            <div className="shrink-0 text-[14px] leading-[1.25] whitespace-nowrap text-ink-2">{amount.detail}</div>
          </div>
        </div>
      ) : (
        <>
          <div className="flex min-w-0 flex-1 flex-col text-left">
            {titleText}
            {subtitleText}
          </div>
          {trailing}
        </>
      )}
      {(trailing === undefined || chevron) && <Chevron />}
    </>
  );
  const className = cx(
    'flex w-full gap-3 rounded-[12px] py-2.5',
    alignTop ? 'items-start' : 'items-center',
    !onClick && dim && 'opacity-45',
  );
  if (!onClick) {
    return <div className={className}>{body}</div>;
  }
  return (
    <button type="button" aria-label={label} onClick={onClick} className={cx(className, 'hover:bg-ink/[0.03]')}>
      {body}
    </button>
  );
}

/** A row that selects one of more choices. The selected one has a check. */
export function ChoiceRow({
  icon,
  leading,
  title,
  subtitle,
  value,
  selected,
  onClick,
}: {
  icon?: ModernIconName;
  leading?: ReactNode;
  title: string;
  subtitle?: string;
  /** Shows before the check. */
  value?: string;
  selected: boolean;
  onClick: Tap;
}) {
  return (
    <div aria-selected={selected} role="option">
      <Row
        icon={icon}
        leading={leading}
        title={title}
        subtitle={subtitle}
        onClick={onClick}
        trailing={
          <span className="flex shrink-0 items-center gap-3">
            {value && <span className="text-[16px]">{value}</span>}
            <span className="flex size-4 items-center justify-center">{selected && <Icon name="check" size={16} />}</span>
          </span>
        }
      />
    </div>
  );
}

/** A row with a switch. */
export function SwitchRow({
  icon,
  title,
  subtitle,
  value,
  onChange,
}: {
  icon?: ModernIconName;
  title: string;
  subtitle?: string;
  value: boolean;
  /** Null dims the row. */
  onChange: ((next: boolean) => void) | null;
}) {
  return (
    <div role="switch" aria-checked={value} aria-label={title}>
      <Row
        icon={icon}
        title={title}
        subtitle={subtitle}
        onClick={onChange ? () => onChange(!value) : null}
        trailing={<Toggle on={value} />}
      />
    </div>
  );
}

/** The track and knob of a switch. */
export function Toggle({ on }: { on: boolean }) {
  return (
    <span className={cx('relative inline-flex h-5 w-[30px] shrink-0 rounded-full transition-colors', on ? 'bg-accent' : 'bg-ink-2')}>
      <span
        className={cx(
          'absolute top-[2.5px] size-[15px] rounded-full transition-[left]',
          on ? 'left-[14px] bg-white' : 'left-px bg-canvas',
        )}
      />
    </span>
  );
}

/** A row with no tap: an icon in a circle, a title, an optional second line and an optional end. */
export function FactRow({
  icon,
  title,
  subtitle,
  detail,
  trailing,
  accent = false,
  positive = false,
}: {
  icon: ModernIconName;
  title: ReactNode;
  subtitle?: ReactNode;
  /** Shows under the second line. */
  detail?: ReactNode;
  trailing?: ReactNode;
  accent?: boolean;
  positive?: boolean;
}) {
  return (
    <div className="flex items-center gap-3 py-2.5">
      <IconCircle icon={icon} accent={accent} positive={positive} />
      <div className="flex min-w-0 flex-1 flex-col">
        <div className="truncate text-[16px] leading-[1.25]">{title}</div>
        {subtitle && <div className="line-clamp-2 text-[14px] leading-[1.25] text-ink-2">{subtitle}</div>}
        {detail}
      </div>
      {trailing}
    </div>
  );
}

/** A grey label with a value at the right. A tap copies or opens the value when onClick is set. */
export function ValueRow({
  label,
  value,
  valueClassName,
  onClick,
  title,
  chevron = false,
}: {
  label: ReactNode;
  value: ReactNode;
  valueClassName?: string;
  onClick?: Tap;
  /** The full value, as a tooltip. */
  title?: string;
  /** Shows a chevron after the value. */
  chevron?: boolean;
}) {
  const body = (
    <>
      <span className="line-clamp-4 max-w-[60%] text-left text-ink-2">{label}</span>
      <span className={cx('line-clamp-6 min-w-0 flex-1 text-right break-words', valueClassName)} title={title}>
        {value}
      </span>
      {chevron && <span className="flex h-[1.25em] items-center"><Chevron /></span>}
    </>
  );
  const className = 'flex w-full items-start gap-4 rounded-[6px] py-2 text-[14px] leading-[1.25]';
  if (!onClick) {
    return <div className={className}>{body}</div>;
  }
  return (
    <button type="button" onClick={onClick} className={cx(className, 'hover:bg-ink/[0.03]')}>
      {body}
    </button>
  );
}

/** A grey label and a value on one line, such as the balance after a payment. */
export function SumRow({ label, value, onClick }: { label: string; value: ReactNode; onClick?: Tap }) {
  const body = (
    <>
      <span className="text-ink-2">{label}</span>
      <span className="line-clamp-3 min-w-0 flex-1 text-right">{value}</span>
      {onClick && <Icon name="chevronDown" size={12} className="-ml-2 shrink-0 text-ink-2" />}
    </>
  );
  const className = 'flex w-full items-center gap-4 rounded-[6px] py-2 text-[16px] leading-[1.25]';
  return onClick ? (
    <button type="button" onClick={onClick} className={cx(className, 'hover:bg-ink/[0.03]')}>
      {body}
    </button>
  ) : (
    <div className={className}>{body}</div>
  );
}

/** The heading of a group of rows in a panel. */
export function GroupTitle({ children }: { children: ReactNode }) {
  return <h3 className="pt-5 pb-1 text-[18px] leading-[1.25] font-medium">{children}</h3>;
}

/** A bold text link, such as "See All ›". */
export function Link({ label, onClick }: { label: string; onClick: Tap }) {
  return (
    <button
      type="button"
      disabled={!onClick}
      onClick={onClick ?? undefined}
      className="shrink-0 rounded-[6px] py-1.5 text-[14px] leading-[1.25] font-medium whitespace-nowrap hover:text-accent disabled:opacity-45"
    >
      {label}
    </button>
  );
}

/** A heading with links at the right, above a card. */
export function SectionHead({ title, size = 22, actions }: { title: string; size?: number; actions?: ReactNode }) {
  return (
    <div className="flex flex-wrap items-center justify-between gap-x-5">
      <h2 style={{ fontSize: size }} className="leading-[1.25] font-medium">
        {title}
      </h2>
      {actions && <div className="flex flex-wrap gap-x-5">{actions}</div>}
    </div>
  );
}

/** The head of a page: an optional round back button, the title, and actions at the right. */
/** A title of one line shrinks to fit. A title of more lines wraps at full size. */
export function PageHead({
  title,
  titleLines = 1,
  onBack,
  actions,
}: {
  title: string;
  titleLines?: Lines;
  onBack?: Tap;
  actions?: ReactNode;
}) {
  return (
    <div className="flex min-h-11 items-center gap-3 pb-4">
      {onBack && <RoundButton icon="arrowLeft" label="Back" onClick={onBack} />}
      <h1 className={cx('min-w-0 flex-1', titleLines !== 1 && cx('text-[28px] leading-[1.25] break-words', clamp[titleLines]))}>
        {titleLines !== 1 ? title : <FitText text={title} className="[--fit:28px]" />}
      </h1>
      {actions}
    </div>
  );
}

/** The full-width button at the end of a panel or a form. */
export function Button({
  label,
  onClick,
  secondary = false,
  onCanvas = false,
  destructive = false,
  loading = false,
  loadingLabel,
  type = 'button',
  icon,
}: {
  label: string;
  /** Null dims the button. */
  onClick: Tap;
  /** Shows before the label. */
  icon?: ModernIconName;
  secondary?: boolean;
  /** A secondary button on the page background, not on a card. */
  onCanvas?: boolean;
  destructive?: boolean;
  loading?: boolean;
  /** Shows beside the spinner while the button loads. */
  loadingLabel?: string;
  type?: 'button' | 'submit';
}) {
  const dim = !onClick && !loading && type === 'button';
  return (
    <button
      type={type}
      disabled={dim || loading}
      aria-busy={loading}
      onClick={onClick ?? undefined}
      className={cx(
        'flex h-[52px] w-full items-center justify-center gap-2.5 rounded-[26px] px-5 text-[16px] font-medium',
        dim
          ? 'bg-sunken text-ink-2'
          : destructive
            ? 'bg-sunken text-negative hover:brightness-95'
            : secondary
              ? cx(onCanvas ? 'bg-sunken' : 'bg-canvas', 'text-ink hover:brightness-95')
              : 'bg-ink text-surface hover:bg-ink/90',
      )}
    >
      {loading ? (
        <>
          <Spinner />
          {loadingLabel && <span className="truncate">{loadingLabel}</span>}
        </>
      ) : icon ? (
        <>
          <Icon name={icon} size={18} />
          {label}
        </>
      ) : (
        label
      )}
    </button>
  );
}

/** A small turning ring in the colour of the text. */
export function Spinner({ size = 20 }: { size?: number }) {
  return (
    <span
      role="status"
      aria-label="Loading"
      style={{ width: size, height: size }}
      className="inline-block shrink-0 animate-spin rounded-full border-2 border-current border-r-transparent"
    />
  );
}

/** The grey line of a card with no rows. */
export function Empty({ children }: { children: ReactNode }) {
  return <div className="line-clamp-3 py-6 text-center text-[16px] leading-[1.25] text-ink-2">{children}</div>;
}

const errorClassName = /(^|: )(?:Exception|Bad state|[A-Za-z]*(?:Exception|Error)): /g;
const rpcCode = /(^|: )\[[a-z][A-Za-z_]*\] /g;

/** text with no exception class name and no RPC code, and with a capital first letter. */
export function plainError(text: string): string {
  const plain = text.replace(errorClassName, '$1').replace(rpcCode, '$1');
  return plain === '' ? plain : plain[0].toUpperCase() + plain.slice(1);
}

/** Why a card could not read its data. */
export function CardError({ error }: { error: string | null | undefined }) {
  if (!error) {
    return null;
  }
  return (
    <div role="alert" className="line-clamp-6 pt-2 text-[14px] leading-[1.25] break-words text-negative">
      {plainError(error)}
    </div>
  );
}

/** The error of a form, above its button. */
export function FormError({ error }: { error: string | null | undefined }) {
  if (!error) {
    return null;
  }
  return (
    <div role="alert" className="pb-3 text-center text-[14px] leading-[1.25] break-words text-negative">
      {plainError(error)}
    </div>
  );
}

/** A line of text in the middle of a panel, above its button. */
export function Note({ children }: { children: ReactNode }) {
  return <div className="py-2 text-center text-[14px] leading-[1.25]">{children}</div>;
}

/** The large value at the top of a panel, with a grey line under it. */
export function BigValue({ value, detail }: { value: string; detail?: ReactNode }) {
  return (
    <div className="flex flex-col items-center gap-1.5 py-4 text-center">
      <div className="max-w-full truncate text-[34px] leading-[1.25] font-medium">{value}</div>
      {detail && <div className="line-clamp-2 text-[16px] leading-[1.25] text-ink-2">{detail}</div>}
    </div>
  );
}

/** The groups of four characters of an address. */
export function addressChunks(address: string): string[] {
  const chunks: string[] = [];
  for (let i = 0; i < address.length; i += 4) {
    chunks.push(address.slice(i, i + 4));
  }
  return chunks;
}

/** An address in groups of four characters, in turn black and grey. */
export function Address({ address, size = 16, center = false }: { address: string; size?: number; center?: boolean }) {
  return (
    <span
      style={{ fontSize: size, columnGap: size / 4 }}
      className={cx('flex flex-wrap leading-[1.5]', center && 'justify-center')}
    >
      <span className="sr-only">{address}</span>
      {addressChunks(address).map((chunk, i) => (
        // biome-ignore lint/suspicious/noArrayIndexKey: the chunks of one address keep their order.
        <span key={i} aria-hidden="true" className={i % 2 === 0 ? 'text-ink' : 'text-ink-2'}>
          {chunk}
        </span>
      ))}
    </span>
  );
}

/** Tabs as pills. The selected one has a fill. The row scrolls where it does not fit. */
export function PillTabs<T extends string>({
  tabs,
  selected,
  onChange,
  onCard = true,
}: {
  tabs: readonly { id: T; label: string }[];
  selected: T;
  onChange: (id: T) => void;
  /** The tabs stand on a card. False is for tabs on the page. */
  onCard?: boolean;
}) {
  return (
    <div role="tablist" className="flex overflow-x-auto [scrollbar-width:none]">
      {tabs.map((tab) => {
        const on = tab.id === selected;
        return (
          <button
            key={tab.id}
            type="button"
            role="tab"
            aria-selected={on}
            onClick={() => onChange(tab.id)}
            className={cx(
              'grid h-10 shrink-0 place-items-center rounded-[20px] px-4 text-[14px] whitespace-nowrap',
              on && (onCard ? 'bg-canvas' : 'bg-surface'),
            )}
          >
            {/* Each tab keeps the width of its bold label, so no tab moves when the selection changes. */}
            <span aria-hidden="true" className="invisible col-start-1 row-start-1 font-medium">
              {tab.label}
            </span>
            <span className={cx('col-start-1 row-start-1', on && 'font-medium')}>{tab.label}</span>
          </button>
        );
      })}
    </div>
  );
}

/** An active filter. A tap clears it. */
export function FilterPill({ label, onClear, onCard = false }: { label: string; onClear: () => void; onCard?: boolean }) {
  return (
    <button
      type="button"
      aria-label={`Clear ${label}`}
      onClick={onClear}
      className={cx(
        'inline-flex h-9 items-center gap-2 rounded-[18px] px-3.5 text-[14px] font-medium',
        onCard ? 'bg-canvas' : 'bg-surface',
      )}
    >
      {label}
      <Icon name="x" size={10} />
    </button>
  );
}

/** A small card: a title with a chevron, an orange icon, a large value and a grey line. */
export function StatCard({
  title,
  icon,
  value,
  detail,
  onClick,
  corner,
}: {
  title: string;
  icon: ModernIconName;
  /** Unset leaves out the large value. */
  value?: string;
  detail: ReactNode;
  onClick: Tap;
  /** A control at the top right in place of the chevron, such as a close button. */
  corner?: ReactNode;
}) {
  const card = (
    <button
      type="button"
      disabled={!onClick}
      onClick={onClick ?? undefined}
      className="flex h-full w-full flex-col items-start rounded-[20px] bg-surface p-4 text-left enabled:hover:brightness-[0.98]"
    >
      <span className={cx('flex w-full items-center', value === undefined && 'min-h-10')}>
        <span className={cx('min-w-0 flex-1 text-[16px]', value === undefined ? 'line-clamp-2 leading-[1.25]' : 'truncate')}>{title}</span>
        {corner === undefined ? <Chevron /> : <span className="size-6 shrink-0" />}
      </span>
      <span className="mt-4 text-accent">
        <Icon name={icon} size={24} />
      </span>
      {value !== undefined && <span className="mt-5 max-w-full truncate text-[22px] leading-[1.25]">{value}</span>}
      <span className="mt-1 text-[14px] text-ink-2">{detail}</span>
    </button>
  );
  if (corner === undefined) {
    return card;
  }
  return (
    <div className="relative h-full">
      {card}
      <span className={cx('absolute top-4 right-4 flex items-center', value === undefined ? 'h-10' : 'h-6')}>{corner}</span>
    </div>
  );
}

/** Cards of the same height in a grid of as many columns as fit. */
export function CardGrid({ minCardWidth, children }: { minCardWidth: number; children: ReactNode }) {
  return (
    <div className="grid gap-4" style={{ gridTemplateColumns: `repeat(auto-fit, minmax(${minCardWidth}px, 1fr))` }}>
      {children}
    </div>
  );
}

/** Rows in two columns, or in one column where there is no room for two. */
export function RowGrid({ children }: { children: ReactNode }) {
  return (
    <div className="@container">
      <div className="grid grid-cols-1 gap-x-8 @min-[560px]:grid-cols-2">{children}</div>
    </div>
  );
}

/** The round buttons of a Home page, on one line. */
export function ActionRow({ children }: { children: ReactNode }) {
  const count = Math.min(Children.toArray(children).length, roomyAt.length - 1);
  return (
    <div className="@container/actions">
      <div className={cx('flex items-start justify-center gap-1', roomyAt[count].gap)}>
        <RoomyActions value={roomyAt[count].button}>{children}</RoomyActions>
      </div>
    </div>
  );
}

/** The classes that give the actions of a row their full size, where the row has room for n cells of 88 px with 16 px between. */
const roomyAt = [
  { gap: '', button: '' },
  { gap: '@min-[88px]/actions:gap-4', button: '@min-[88px]/actions:size-[72px]' },
  { gap: '@min-[192px]/actions:gap-4', button: '@min-[192px]/actions:size-[72px]' },
  { gap: '@min-[296px]/actions:gap-4', button: '@min-[296px]/actions:size-[72px]' },
  { gap: '@min-[400px]/actions:gap-4', button: '@min-[400px]/actions:size-[72px]' },
  { gap: '@min-[504px]/actions:gap-4', button: '@min-[504px]/actions:size-[72px]' },
  { gap: '@min-[608px]/actions:gap-4', button: '@min-[608px]/actions:size-[72px]' },
];

const RoomyActions = createContext('');

/** A large round button with its name under it. */
export function Action({
  icon,
  label,
  onClick,
  loading = false,
  onCard = false,
}: {
  icon: ModernIconName;
  label: string;
  onClick: Tap;
  loading?: boolean;
  onCard?: boolean;
}) {
  const roomy = useContext(RoomyActions);
  return (
    <button
      type="button"
      disabled={!onClick || loading}
      onClick={onClick ?? undefined}
      className={cx('flex w-[88px] min-w-0 flex-col items-center gap-2.5', !onClick && !loading && 'opacity-45')}
    >
      <span
        className={cx(
          'flex size-[60px] items-center justify-center rounded-full',
          roomy,
          onCard ? 'bg-canvas' : 'bg-surface',
        )}
      >
        {loading ? <Spinner /> : <Icon name={icon} size={20} />}
      </span>
      <span className="text-[14px] whitespace-nowrap">{label}</span>
    </button>
  );
}

/** Grey rows for a list that loads. */
export function SkeletonRows({ label, count = 3 }: { label: string; count?: number }) {
  return (
    <div role="status" aria-label={label} className="flex flex-col">
      {Array.from({ length: count }, (_, i) => (
        // biome-ignore lint/suspicious/noArrayIndexKey: the rows are all the same.
        <div key={i} className="flex animate-pulse items-center gap-3 py-2.5">
          <span className="size-11 shrink-0 rounded-full bg-canvas" />
          <span className="flex flex-1 flex-col gap-1.5">
            <span className="h-4 w-1/3 rounded bg-canvas" />
            <span className="h-3.5 w-1/2 rounded bg-canvas" />
          </span>
          <span className="h-4 w-24 rounded bg-canvas" />
        </div>
      ))}
    </div>
  );
}

/** The green check of a step that is done. */
export function DoneMark() {
  return (
    <span className="flex size-14 items-center justify-center rounded-full bg-positive text-white">
      <Icon name="check" size={24} />
    </span>
  );
}

/** The end of a form that did its work: a green check, what happened, and rows with the details. */
export function Done({ title, address, children }: { title: string; address?: string; children?: ReactNode }) {
  return (
    <div className="flex flex-col pt-4">
      <DoneMark />
      <div className="mt-5 line-clamp-4 text-[28px] leading-[1.25]">{title}</div>
      {address && (
        <div className="mt-2">
          <Address address={address} />
        </div>
      )}
      <div className="mt-4">{children}</div>
    </div>
  );
}

/** An outpoint with a short transaction id, such as "77d0…a9e4:1". */
export function shortOutput(outpoint: string): string {
  const cut = outpoint.lastIndexOf(':');
  return cut < 0 ? shortId(outpoint) : `${shortId(outpoint.slice(0, cut))}${outpoint.slice(cut)}`;
}
