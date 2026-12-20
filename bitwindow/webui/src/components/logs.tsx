'use client';

import { Code, ConnectError } from '@connectrpc/connect';
import { useRouter, useSearchParams } from 'next/navigation';
import { type ReactNode, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { Tabs } from '@/components/explorer-parts';
import { Select } from '@/components/news-parts';
import { Card, cx, InlineError } from '@/components/ui';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import {
  addFileLines,
  maxLogLines,
  addProcessLines,
  bitwindowLog,
  logsPath,
  logTargets,
  logTime,
  type LogTarget,
  parseAnsi,
  parseFileLine,
  type ProcessLine,
  processTail,
  stripLogTimestamp,
} from '@/lib/logs';
import { useBinaries } from '@/lib/queries';
import { useClient } from '@/lib/rpc';

const fileTail = maxLogLines;
const stickSlack = 50;

const ansiClass: Record<string, string> = {
  black: 'text-[#000000]',
  red: 'text-[#F44336]',
  green: 'text-[#4CAF50]',
  yellow: 'text-[#FFEB3B]',
  blue: 'text-[#2196F3]',
  purple: 'text-[#9C27B0]',
  cyan: 'text-[#00BCD4]',
};

type StreamState = { error: string | null; missing: boolean };

/** Reads a log stream while the component lives and opens it again after an error or an end. */
function useLogStream<T>(
  open: (signal: AbortSignal) => AsyncIterable<T>,
  onOpen: () => void,
  onMessage: (message: T) => void,
): StreamState {
  const [state, setState] = useState<StreamState>({ error: null, missing: false });
  const refs = useRef({ open, onOpen, onMessage });
  useEffect(() => {
    refs.current = { open, onOpen, onMessage };
  });
  useEffect(() => {
    const abort = new AbortController();
    let wait = 500;
    (async () => {
      while (!abort.signal.aborted) {
        refs.current.onOpen();
        try {
          for await (const message of refs.current.open(abort.signal)) {
            wait = 500;
            setState({ error: null, missing: false });
            refs.current.onMessage(message);
          }
        } catch (err) {
          if (abort.signal.aborted) {
            return;
          }
          const connectErr = ConnectError.from(err);
          if (connectErr.code === Code.Unauthenticated) {
            return;
          }
          setState(
            connectErr.code === Code.NotFound
              ? { error: null, missing: true }
              : { error: connectErr.rawMessage, missing: false },
          );
        }
        await new Promise((resolve) => setTimeout(resolve, wait));
        wait = Math.min(wait * 2, 10_000);
      }
    })();
    return () => abort.abort();
  }, []);
  return state;
}

/** Holds batches until the next frame, so a fast log renders once per frame. */
function useFrameBatch<T>(flush: (batch: T[]) => void): (items: T[]) => void {
  const pending = useRef<T[]>([]);
  const frame = useRef<number | null>(null);
  const flushRef = useRef(flush);
  useEffect(() => {
    flushRef.current = flush;
  });
  useEffect(
    () => () => {
      if (frame.current !== null) {
        cancelAnimationFrame(frame.current);
      }
    },
    [],
  );
  return (items) => {
    pending.current.push(...items);
    if (frame.current === null) {
      frame.current = requestAnimationFrame(() => {
        frame.current = null;
        const batch = pending.current;
        pending.current = [];
        flushRef.current(batch);
      });
    }
  };
}

/** A scroll box that stays at the bottom while the user has not scrolled up. */
function StickyScroll({ count, children, label }: { count: number; children: ReactNode; label: string }) {
  const box = useRef<HTMLDivElement>(null);
  const stick = useRef(true);
  useLayoutEffect(() => {
    if (stick.current && box.current && count >= 0) {
      box.current.scrollTop = box.current.scrollHeight;
    }
  }, [count]);
  return (
    <div
      ref={box}
      role="log"
      aria-label={label}
      onScroll={(e) => {
        const el = e.currentTarget;
        stick.current = el.scrollHeight - el.scrollTop - el.clientHeight <= stickSlack;
      }}
      className="min-h-0 flex-1 overflow-y-auto pb-[100px] select-text"
    >
      {children}
    </div>
  );
}

function LogRow({ timestamp, children }: { timestamp: string | null; children: ReactNode }) {
  return (
    <div className="flex flex-col gap-1 border-b border-line px-2 py-[9px] sm:flex-row sm:gap-0">
      <span className="shrink-0 text-[12px] text-ink-2 sm:w-[166px]">{timestamp ?? ''}</span>
      <div className="min-w-0 flex-1">{children}</div>
    </div>
  );
}

function LogCard({ title, children }: { title: string; children: ReactNode }) {
  return (
    <Card className="flex min-h-0 flex-1 flex-col overflow-hidden">
      <h2 className="shrink-0 px-4 pt-[14px] pb-[10px] text-[16px] font-semibold">{title}</h2>
      <div className="flex min-h-0 flex-1 flex-col px-2">{children}</div>
    </Card>
  );
}

function FileLogs({ target }: { target: LogTarget }) {
  const orchestrator = useClient(OrchestratorService);
  const [lines, setLines] = useState<string[]>([]);
  const fresh = useRef(true);
  const push = useFrameBatch<{ lines: string[]; shrank: boolean }>((batch) =>
    setLines((kept) => batch.reduce((acc, b) => addFileLines(acc, b.lines, b.shrank), kept)),
  );
  const state = useLogStream(
    (signal) =>
      orchestrator.streamLogFile({ name: target.name, tail: fileTail }, { signal }),
    () => {
      fresh.current = true;
    },
    (msg) => {
      push([{ lines: msg.lines, shrank: msg.shrank || fresh.current }]);
      fresh.current = false;
    },
  );
  const rows = useMemo(() => lines.map(parseFileLine), [lines]);
  const now = new Date();
  return (
    <LogCard title={target.title}>
      <InlineError>{state.error}</InlineError>
      {state.missing ? (
        <div className="m-auto text-[12px] text-ink-2">Log file not found.</div>
      ) : (
        <StickyScroll count={rows.length} label={`${target.title} file`}>
          {rows.map((row, i) => (
            // biome-ignore lint/suspicious/noArrayIndexKey: log lines have no id and only append
            <LogRow key={i} timestamp={row.timestamp ? logTime(row.timestamp, now) : null}>
              <div className="overflow-x-auto font-mono text-[12px] whitespace-pre">
                {parseAnsi(row.message).map((span, j) => (
                  <span
                    // biome-ignore lint/suspicious/noArrayIndexKey: spans keep their order
                    key={j}
                    className={cx(span.color ? ansiClass[span.color] : 'text-ink', span.bold && 'font-semibold')}
                  >
                    {span.text}
                  </span>
                ))}
              </div>
            </LogRow>
          ))}
        </StickyScroll>
      )}
    </LogCard>
  );
}

function ProcessStream({
  name,
  onBatch,
  onFresh,
  onError,
}: {
  name: string;
  onBatch: (lines: ProcessLine[]) => void;
  onFresh: () => void;
  onError: (name: string, error: string | null) => void;
}) {
  const orchestrator = useClient(OrchestratorService);
  const cursor = useRef<{ runId: string; sequence: bigint } | null>(null);
  const state = useLogStream(
    (signal) =>
      orchestrator.streamLogs(
        {
          name,
          tail: processTail,
          runId: cursor.current?.runId ?? '',
          afterSequence: cursor.current?.sequence ?? BigInt(0),
        },
        { signal },
      ),
    () => {
      if (cursor.current === null) {
        onFresh();
      }
    },
    (msg) => {
      cursor.current = { runId: msg.runId, sequence: msg.sequence };
      onBatch([
        {
          key: `${name}/${msg.runId}/${msg.sequence}`,
          timestamp: new Date(Number(msg.timestampUnix) * 1000),
          message: msg.line,
          stderr: msg.stream === 'stderr',
        },
      ]);
    },
  );
  useEffect(() => onError(name, state.error), [name, state.error, onError]);
  return null;
}

function ProcessLogs({ target, names }: { target: LogTarget; names: string[] }) {
  const [lines, setLines] = useState<ProcessLine[]>([]);
  const [errors, setErrors] = useState<Record<string, string | null>>({});
  const push = useFrameBatch<ProcessLine>((batch) => setLines((kept) => addProcessLines(kept, batch)));
  const onError = useMemo(
    () => (name: string, error: string | null) =>
      setErrors((all) => (all[name] === error ? all : { ...all, [name]: error })),
    [],
  );
  const shownErrors = names.map((n) => errors[n]).filter((e): e is string => !!e);
  const now = new Date();
  return (
    <LogCard title={target.title}>
      {names.map((name) => (
        <ProcessStream
          key={name}
          name={name}
          onBatch={push}
          onFresh={() => setLines((kept) => kept.filter((l) => !l.key.startsWith(`${name}/`)))}
          onError={onError}
        />
      ))}
      {shownErrors.map((e) => (
        <InlineError key={e}>{e}</InlineError>
      ))}
      {lines.length === 0 ? (
        <div className="m-auto px-4 text-center text-[12px] text-ink-2">
          No process logs captured yet. Logs will appear here when binaries start.
        </div>
      ) : (
        <StickyScroll count={lines.length} label={`${target.title} process output`}>
          {lines.map((line) => (
            <LogRow key={line.key} timestamp={logTime(line.timestamp, now)}>
              <div className="flex items-start gap-6 text-[12px]">
                {line.stderr && <span className="shrink-0 text-negative">ERR</span>}
                <span className={cx('min-w-0 flex-1 whitespace-pre-wrap [overflow-wrap:anywhere]', line.stderr ? 'text-negative' : 'text-ink')}>
                  {stripLogTimestamp(line.message)}
                </span>
              </div>
            </LogRow>
          ))}
        </StickyScroll>
      )}
    </LogCard>
  );
}

/** The file log and the process output of one binary, picked by the "name" search parameter. */
export function LogsPage() {
  const router = useRouter();
  const name = useSearchParams().get('name') ?? bitwindowLog;
  const binaries = useBinaries().data ?? [];
  const targets = logTargets(binaries);
  const target = targets.find((t) => t.name === name) ?? { name, title: `${name} Logs` };
  const processNames =
    name === bitwindowLog
      ? binaries
          .filter((b) => b.name !== 'drivechaind' && b.name !== bitwindowLog && (b.running || b.connected || b.initializing))
          .map((b) => b.name)
      : [name];

  const picker = (
    <Select
      label="Log"
      value={target.name}
      options={targets.map((t) => ({ value: t.name, label: t.title }))}
      onChange={(next) => router.replace(logsPath(next))}
      className="mb-2 w-full sm:w-[240px]"
    />
  );

  return (
    <Tabs
      className="flex-1"
      leading={picker}
      tabs={[
        {
          label: 'File Logs',
          content: <FileLogs key={target.name} target={target} />,
        },
        {
          label: 'Process Output',
          content: (
            <ProcessLogs key={target.name} target={target} names={processNames} />
          ),
        },
      ]}
    />
  );
}
