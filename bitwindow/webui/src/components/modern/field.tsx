'use client';

import { type InputHTMLAttributes, type ReactNode, type RefObject, useEffect, useId, useLayoutEffect, useRef, useState } from 'react';
import { Icon, type ModernIconName } from '@/components/modern/icon';
import { IconCircle, Link, plainError } from '@/components/modern/parts';
import { cx, Menu } from '@/components/ui';

/** The grey label over a control of a form, and a grey or red line under it. */
export function Labelled({
  label,
  htmlFor,
  detail,
  error,
  children,
}: {
  label?: string;
  htmlFor?: string;
  /** Shows under the control. */
  detail?: ReactNode;
  /** Shows under the control in red, in place of detail. */
  error?: string | null;
  children: ReactNode;
}) {
  return (
    <div className="flex flex-col gap-1.5">
      {label && (
        <label htmlFor={htmlFor} className="text-[14px] leading-[1.25] text-ink-2">
          {label}
        </label>
      )}
      {children}
      {error ? (
        <div role="alert" className="text-[14px] leading-[1.25] break-words text-negative">
          {plainError(error)}
        </div>
      ) : (
        detail && <div className="text-[14px] leading-[1.25] text-ink-2">{detail}</div>
      )}
    </div>
  );
}

/** Focuses ref once after the first render when on is true. */
function useAutoFocus(ref: RefObject<HTMLInputElement | HTMLTextAreaElement | null>, on: boolean | 'select') {
  useEffect(() => {
    if (on) {
      ref.current?.focus();
    }
    if (on === 'select') {
      ref.current?.select();
    }
  }, [ref, on]);
}

function boxClass(onCard: boolean, multiline: boolean, trailing: boolean, round: boolean): string {
  return cx(
    'flex gap-2 pl-4',
    round ? 'min-h-11 rounded-[24px] py-[11px]' : 'min-h-[52px] rounded-[14px] py-3.5',
    trailing ? 'pr-2.5' : 'pr-4',
    multiline ? 'items-start' : 'items-center',
    onCard ? 'bg-canvas' : 'bg-surface',
  );
}

type FieldProps = {
  label?: string;
  value: string;
  onChange: (value: string) => void;
  placeholder?: string;
  /** More than one line gives a box of that height, which scrolls. */
  lines?: number;
  /** Shows the text in the small mono font, for a config file. */
  mono?: boolean;
  /** The field stands on a card. False is for a field on the page. */
  onCard?: boolean;
  /** A low box with round ends, for a message field beside a send button. */
  round?: boolean;
  detail?: ReactNode;
  error?: string | null;
  /** Shows at the end of the box, such as a Link or a FieldButton. */
  trailing?: ReactNode;
  disabled?: boolean;
  readOnly?: boolean;
  /** 'select' also selects the text. */
  autoFocus?: boolean | 'select';
  onSubmit?: () => void;
  inputMode?: InputHTMLAttributes<HTMLInputElement>['inputMode'];
  type?: 'text' | 'password';
  autoComplete?: string;
  name?: string;
  id?: string;
};

/** A text field in a filled box, with its label above. */
export function Field({
  label,
  value,
  onChange,
  placeholder,
  lines = 1,
  mono = false,
  onCard = true,
  round = false,
  detail,
  error,
  trailing,
  disabled = false,
  readOnly = false,
  autoFocus = false,
  onSubmit,
  inputMode,
  type = 'text',
  autoComplete = 'off',
  name,
  id,
}: FieldProps) {
  const own = useId();
  const fieldId = id ?? own;
  const area = useRef<HTMLTextAreaElement>(null);
  const line = useRef<HTMLInputElement>(null);
  useAutoFocus(lines > 1 ? area : line, autoFocus);
  const text = cx(
    'w-full min-w-0 flex-1 bg-transparent text-ink outline-none placeholder:text-ink-2',
    mono ? 'font-mono text-[12px] leading-[1.5]' : 'text-[16px] leading-[1.35]',
  );
  return (
    <Labelled label={label} htmlFor={fieldId} detail={detail} error={error}>
      <div className={cx(boxClass(onCard, lines > 1, trailing !== undefined, round), disabled && 'opacity-45')}>
        {lines > 1 ? (
          <textarea
            id={fieldId}
            name={name}
            rows={lines}
            value={value}
            placeholder={placeholder}
            disabled={disabled}
            ref={area}
            readOnly={readOnly}
            spellCheck={false}
            onChange={(e) => onChange(e.target.value)}
            className={cx(text, 'resize-none')}
          />
        ) : (
          <input
            id={fieldId}
            name={name}
            type={type}
            value={value}
            placeholder={placeholder}
            disabled={disabled}
            ref={line}
            readOnly={readOnly}
            inputMode={inputMode}
            autoComplete={autoComplete}
            spellCheck={false}
            onChange={(e) => onChange(e.target.value)}
            onKeyDown={onSubmit ? (e) => e.key === 'Enter' && onSubmit() : undefined}
            className={cx(text, 'text-ellipsis')}
          />
        )}
        {trailing}
      </div>
    </Labelled>
  );
}

/** A small icon button at the end of a Field. */
export function FieldButton({ icon, label, onClick }: { icon: ModernIconName; label: string; onClick: (() => void) | null }) {
  return (
    <button
      type="button"
      aria-label={label}
      title={label}
      disabled={!onClick}
      onClick={onClick ?? undefined}
      className="flex size-6 shrink-0 items-center justify-center rounded-[12px] text-ink hover:bg-ink/5"
    >
      <Icon name={icon} size={16} />
    </button>
  );
}

/**
 * A Field for a password, with an eye that shows the text. It starts hidden.
 * The value goes only to the DOM property, so the secret never shows in an attribute.
 */
export function PasswordField({
  label,
  value,
  onChange,
  placeholder,
  autoComplete,
  error,
  detail,
  onSubmit,
  autoFocus,
  onCard = true,
}: {
  label?: string;
  value: string;
  onChange: (value: string) => void;
  placeholder?: string;
  autoComplete: 'current-password' | 'new-password' | 'off';
  error?: string | null;
  detail?: ReactNode;
  onSubmit?: () => void;
  autoFocus?: boolean;
  onCard?: boolean;
}) {
  const id = useId();
  const [shown, setShown] = useState(false);
  const input = useRef<HTMLInputElement>(null);
  useAutoFocus(input, autoFocus === true);
  useLayoutEffect(() => {
    if (input.current && input.current.value !== value) {
      input.current.value = value;
    }
  }, [value]);
  return (
    <Labelled label={label} htmlFor={id} detail={detail} error={error}>
      <div className={boxClass(onCard, false, true, false)}>
        <input
          ref={input}
          id={id}
          type={shown ? 'text' : 'password'}
          autoComplete={autoComplete}
          autoCapitalize="none"
          autoCorrect="off"
          spellCheck={false}
          placeholder={placeholder}
          onChange={(e) => onChange(e.target.value)}
          onKeyDown={onSubmit ? (e) => e.key === 'Enter' && onSubmit() : undefined}
          className="w-full min-w-0 flex-1 bg-transparent text-[16px] leading-[1.35] text-ink outline-none placeholder:text-ink-2"
        />
        <FieldButton icon={shown ? 'eyeOff' : 'eye'} label={shown ? 'Hide password' : 'Show password'} onClick={() => setShown(!shown)} />
      </div>
    </Labelled>
  );
}

/** A box that shows the selected one of options. A tap opens them as a menu. */
export function Select<T extends string | number>({
  label,
  options,
  selected,
  onChange,
  placeholder = 'Select',
  detail,
  error,
  onCard = true,
}: {
  label?: string;
  options: readonly { value: T; label: string }[];
  selected: T | null;
  /** Null dims the box. */
  onChange: ((value: T) => void) | null;
  placeholder?: string;
  detail?: ReactNode;
  error?: string | null;
  onCard?: boolean;
}) {
  const current = options.find((o) => o.value === selected);
  return (
    <Labelled label={label} detail={detail} error={error}>
      <Menu
        align="left"
        items={options.map((o) => ({ label: o.label, checked: o.value === selected, onSelect: () => onChange?.(o.value) }))}
        trigger={(toggle) => (
          <button
            type="button"
            aria-label={label}
            disabled={!onChange}
            onClick={toggle}
            className={cx(boxClass(onCard, false, true, false), 'w-full text-left disabled:opacity-45')}
          >
            <span className={cx('min-w-0 flex-1 truncate text-[16px]', !current && 'text-ink-2')}>
              {current ? current.label : placeholder}
            </span>
            <Icon name="chevronDown" size={14} className="mr-1.5 shrink-0" />
          </button>
        )}
      />
    </Labelled>
  );
}

/** Controls of a form beside each other, or under each other where there is no room. */
export function FieldPair({ children }: { children: ReactNode }) {
  return (
    <div className="@container">
      <div className="grid grid-cols-1 gap-3 @min-[280px]:grid-flow-col @min-[280px]:auto-cols-fr">{children}</div>
    </div>
  );
}

/** The controls of a form, with the space between them. */
export function Fields({ children }: { children: ReactNode }) {
  return <div className="flex flex-col gap-3">{children}</div>;
}

/** A row of a form that holds a text field: an icon, a small label, the field and a button at the end. */
export function FieldRow({
  icon,
  label,
  placeholder,
  value,
  onChange,
  detail,
  error,
  trailing,
  onSubmit,
}: {
  icon: ModernIconName;
  label: string;
  placeholder: string;
  value: string;
  onChange: (value: string) => void;
  detail?: ReactNode;
  error?: string | null;
  /** Shows at the end of the row. Undefined shows Paste while the field is empty, else a clear button. */
  trailing?: ReactNode;
  onSubmit?: () => void;
}) {
  const id = useId();
  const [pasteError, setPasteError] = useState<string | null>(null);
  const paste = async () => {
    setPasteError(null);
    try {
      const text = (await navigator.clipboard.readText()).trim();
      if (text) {
        onChange(text);
      }
    } catch (e) {
      setPasteError(`Could not paste: ${e instanceof Error ? e.message : String(e)}`);
    }
  };
  const shownError = error ?? pasteError;
  return (
    <div className="flex items-center gap-3 py-2.5">
      <IconCircle icon={icon} />
      <div className="flex min-w-0 flex-1 flex-col">
        <label htmlFor={id} className="text-[16px] leading-[1.25]">
          {label}
        </label>
        <input
          id={id}
          value={value}
          placeholder={placeholder}
          autoComplete="off"
          spellCheck={false}
          onChange={(e) => onChange(e.target.value)}
          onKeyDown={onSubmit ? (e) => e.key === 'Enter' && onSubmit() : undefined}
          className="w-full bg-transparent text-[14px] leading-[1.35] text-ink outline-none placeholder:text-ink-2"
        />
        {shownError ? (
          <div role="alert" className="text-[13px] text-negative">
            {plainError(shownError)}
          </div>
        ) : (
          detail && <div className="text-[13px] text-ink-2">{detail}</div>
        )}
      </div>
      {trailing ??
        (value === '' ? (
          <Link label="Paste" onClick={() => void paste()} />
        ) : (
          <FieldButton icon="x" label="Clear" onClick={() => onChange('')} />
        ))}
    </div>
  );
}

/** The large amount at the top of a form, with the other unit and Max under it. */
export function AmountField({
  value,
  onChange,
  unit,
  other,
  onMax,
  label,
}: {
  /** The amount as the user types it, in unit. */
  value: string;
  onChange: (value: string) => void;
  unit: string;
  /** The same amount in the other unit, such as "0 sats". */
  other?: ReactNode;
  /** Null leaves out Max. */
  onMax?: (() => void) | null;
  /** Says what the amount is, on the line under it. */
  label?: string;
}) {
  return (
    <div className="flex flex-col items-center pt-3 pb-5">
      <label className="flex max-w-full items-baseline justify-center gap-2.5 text-[40px] leading-[1.25] font-medium">
        <input
          aria-label="Amount"
          inputMode="decimal"
          autoComplete="off"
          placeholder="0"
          value={value}
          style={{ width: `${Math.max(1, value.length)}ch` }}
          onChange={(e) => onChange(e.target.value.replace(',', '.'))}
          className="max-w-full bg-transparent p-0 text-center text-ink outline-none placeholder:text-ink-2"
        />
        <span className="shrink-0">{unit}</span>
      </label>
      <div className="mt-1 flex items-center justify-center gap-4 text-[16px]">
        {label && <span className="text-ink-2">{label}</span>}
        {other && <span className="text-ink-2">{other}</span>}
        {onMax && <Link label="Max" onClick={onMax} />}
      </div>
    </div>
  );
}

/** A field row for a saved text, such as a label. A Save link shows after an edit. */
export function SavedRow({
  icon = 'iconPen',
  label,
  placeholder = '',
  value,
  onSave,
}: {
  icon?: ModernIconName;
  label: string;
  placeholder?: string;
  /** The saved text. */
  value: string;
  /** Saves the text. A throw shows its message under the field. */
  onSave: (text: string) => Promise<void>;
}) {
  const [text, setText] = useState(value);
  const [shownValue, setShownValue] = useState(value);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  if (value !== shownValue) {
    setShownValue(value);
    if (text === shownValue) {
      setText(value);
    }
  }
  const save = async () => {
    setSaving(true);
    setError(null);
    try {
      await onSave(text.trim());
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
    } finally {
      setSaving(false);
    }
  };
  return (
    <FieldRow
      icon={icon}
      label={label}
      placeholder={placeholder}
      value={text}
      onChange={setText}
      error={error}
      onSubmit={() => void save()}
      trailing={text.trim() === value ? <span /> : <Link label="Save" onClick={saving ? null : () => void save()} />}
    />
  );
}
