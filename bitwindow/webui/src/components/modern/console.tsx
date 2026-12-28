'use client';

import { type KeyboardEvent, type ReactNode, type RefObject, useEffect, useId, useRef } from 'react';
import { Field, FieldButton } from '@/components/modern/field';
import { Icon } from '@/components/modern/icon';
import { CardHead, GroupTitle, Spinner } from '@/components/modern/parts';
import { cx } from '@/components/ui';
import { type Completion, type ConsoleEntry, consoleTime } from '@/lib/console';

/** The card of a console, which fills the height of the page. */
export function ConsoleCard({ children }: { children: ReactNode }) {
  return (
    <section className="flex h-[calc(100dvh-220px)] min-h-[360px] flex-col rounded-[20px] bg-surface p-5">{children}</section>
  );
}

/** The results of a console over its input. The commands show before the first result, and while the user types. */
export function Console({
  entries,
  commands,
  suggestions,
  onCommand,
  showServices,
  service,
  value,
  onChange,
  onKeyDown,
  onRun,
  field,
  phone = false,
}: {
  entries: ConsoleEntry[];
  /** Every command, with the service that runs it. */
  commands: Completion[];
  /** The commands that match the input. */
  suggestions: Completion[];
  onCommand: (command: Completion) => void;
  /** More than one service can run a command. */
  showServices: boolean;
  /** The service that the input goes to. */
  service: string;
  value: string;
  onChange: (value: string) => void;
  onKeyDown: (e: KeyboardEvent<HTMLDivElement>) => void;
  onRun: () => void;
  /** Holds the input field. */
  field: RefObject<HTMLDivElement | null>;
  phone?: boolean;
}) {
  const id = useId();
  const output = useRef<HTMLDivElement>(null);
  const typed = value !== '';
  useEffect(() => {
    const el = output.current;
    if (entries.length > 0 && el) {
      el.scrollTo?.({ top: el.scrollHeight, behavior: 'smooth' });
    }
  }, [entries]);
  const answered = (requestId: string) => entries.some((e) => e.requestId === requestId && e.type !== 'command');
  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div ref={output} role="log" aria-label="Console output" className="min-h-0 flex-1 overflow-y-auto select-text">
        {entries.length > 0
          ? entries.map((entry) => <Entry key={entry.id} entry={entry} waits={entry.type === 'command' && !answered(entry.requestId)} />)
          : !typed && (
              <>
                <CardHead title="Commands" />
                <div className="pt-2">
                  {commands.map((c) => (
                    <CommandRow key={`${c.service.name}/${c.command}`} command={c} showService={showServices} tab={false} onClick={() => onCommand(c)} />
                  ))}
                </div>
              </>
            )}
      </div>
      {suggestions.length > 0 && (
        <div className="max-h-[176px] shrink-0 overflow-y-auto">
          <GroupTitle>Commands</GroupTitle>
          <div role="listbox" aria-label="Command suggestions">
            {suggestions.map((c, i) => (
              <CommandRow
                key={`${c.service.name}/${c.command}`}
                command={c}
                showService={showServices}
                tab={i === 0 && !phone}
                option
                onClick={() => onCommand(c)}
              />
            ))}
          </div>
        </div>
      )}
      <div ref={field} className="shrink-0 pt-3" onKeyDown={onKeyDown}>
        <label htmlFor={id} className="sr-only">
          Command
        </label>
        <Field
          id={id}
          value={value}
          onChange={onChange}
          placeholder={service}
          autoFocus
          trailing={
            <span className="flex shrink-0 items-center gap-2">
              {typed && <span className="text-[14px] text-ink-2">{service}</span>}
              <FieldButton icon="paperPlane" label="Run" onClick={onRun} />
            </span>
          }
        />
      </div>
    </div>
  );
}

function CommandRow({
  command,
  showService,
  tab,
  option = false,
  onClick,
}: {
  command: Completion;
  showService: boolean;
  /** The Tab key completes this command. */
  tab: boolean;
  option?: boolean;
  onClick: () => void;
}) {
  return (
    <button
      type="button"
      {...(option ? { role: 'option', 'aria-selected': tab } : {})}
      onMouseDown={(e) => e.preventDefault()}
      onClick={onClick}
      className="flex w-full items-center gap-3 rounded-[6px] py-2 text-left hover:bg-ink/[0.03]"
    >
      <span className="line-clamp-2 min-w-0 flex-1 text-[16px] leading-[1.25] break-all">{command.command}</span>
      {showService && <span className="shrink-0 text-[14px] text-ink-2">{command.service.name}</span>}
      {tab ? (
        <span className="shrink-0 text-[14px] text-ink-2">tab</span>
      ) : (
        <Icon name="chevronRight" size={14} className="shrink-0 text-ink-2" />
      )}
    </button>
  );
}

/** A command in grey, or its result. */
function Entry({ entry, waits }: { entry: ConsoleEntry; waits: boolean }) {
  if (entry.type === 'command') {
    return (
      <div className="flex items-start gap-3 pt-3 text-ink-2 first:pt-0">
        <span className="line-clamp-[20] min-w-0 flex-1 text-[16px] leading-[1.25] break-words">{entry.content}</span>
        {waits && (
          <span className="pt-[3px]">
            <Spinner size={12} />
          </span>
        )}
        <span className="shrink-0 text-[14px] leading-[1.25]">{consoleTime(entry.timestamp)}</span>
      </div>
    );
  }
  const table = entry.content.includes('\n');
  return (
    <pre
      className={cx(
        'pt-0.5 pb-3 leading-[1.35] whitespace-pre-wrap [overflow-wrap:anywhere]',
        table ? 'font-mono text-[14px]' : 'font-sans text-[16px]',
        entry.type === 'error' ? 'text-negative' : 'text-ink',
      )}
    >
      {entry.content}
    </pre>
  );
}
