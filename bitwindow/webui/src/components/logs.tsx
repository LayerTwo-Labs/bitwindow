'use client';

import { Code, ConnectError } from '@connectrpc/connect';
import { useRouter, useSearchParams } from 'next/navigation';
import { useEffect, useMemo, useRef, useState } from 'react';
import { LogRow } from '@/components/modern/log';
import { ListCard, ToolPage } from '@/components/modern/page';
import { PillTabs } from '@/components/modern/parts';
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
  parseLogLine,
  type ProcessLine,
  processTail,
  stripLogTimestamp,
} from '@/lib/logs';
import { useBinaries } from '@/lib/queries';
import { useClient } from '@/lib/rpc';

const fileTail = maxLogLines;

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

/** The items while the top of the page shows, else the items of the moment the user scrolled away. */
function useHeldWhileAway<T>(items: T[]): { shown: T[]; top: (el: HTMLDivElement | null) => void } {
  const [held, setHeld] = useState<T[] | null>(null);
  const latest = useRef(items);
  latest.current = items;
  const seen = useRef<IntersectionObserver | null>(null);
  const top = (el: HTMLDivElement | null) => {
    seen.current?.disconnect();
    seen.current = null;
    if (el) {
      seen.current = new IntersectionObserver(
        (entries) => setHeld(entries.some((e) => e.isIntersecting) ? null : latest.current),
        { rootMargin: '50px 0px 0px 0px' },
      );
      seen.current.observe(el);
    }
  };
  return { shown: held ?? items, top };
}

/** The lines of a log, the newest on top. */
function LogList({
  title,
  label,
  error,
  empty,
  rows,
}: {
  title: string;
  label: string;
  error?: string | null;
  empty: string;
  rows: { key: string; message: string; detail: string; stderr: boolean }[];
}) {
  const { shown, top } = useHeldWhileAway(rows);
  return (
    <div role="log" aria-label={label}>
      <div ref={top} />
      <ListCard title={title} error={error} empty={empty}>
        {shown.map((row) => (
          <LogRow key={row.key} message={row.message} detail={row.detail} stderr={row.stderr} />
        ))}
      </ListCard>
    </div>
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
  const rows = useMemo(
    () =>
      lines
        .map((line, i) => {
          const parsed = parseLogLine(line);
          return {
            key: `${i}`,
            message: parsed.message,
            detail: [parsed.time, parsed.source].filter((part) => part !== '').join('  '),
            stderr: false,
          };
        })
        .reverse(),
    [lines],
  );
  return (
    <LogList
      title={target.title}
      label={`${target.title} file`}
      error={state.error}
      empty={state.missing ? 'Log file not found.' : 'No log lines yet'}
      rows={rows}
    />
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
  const rows = lines
    .map((line) => {
      const time = logTime(line.timestamp, now);
      return { key: line.key, message: stripLogTimestamp(line.message), detail: line.stderr ? `${time}  ERR` : time, stderr: line.stderr };
    })
    .reverse();
  return (
    <>
      {names.map((name) => (
        <ProcessStream
          key={name}
          name={name}
          onBatch={push}
          onFresh={() => setLines((kept) => kept.filter((l) => !l.key.startsWith(`${name}/`)))}
          onError={onError}
        />
      ))}
      <LogList
        title={target.title}
        label={`${target.title} process output`}
        error={shownErrors.length > 0 ? shownErrors.join('\n') : null}
        empty="No process logs captured yet. Logs will appear here when binaries start."
        rows={rows}
      />
    </>
  );
}

type LogTab = 'file' | 'process';

const logTabs: { id: LogTab; label: string }[] = [
  { id: 'file', label: 'File Logs' },
  { id: 'process', label: 'Process Output' },
];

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

  const [tab, setTab] = useState<LogTab>('file');

  return (
    <ToolPage
      title="Logs"
      filter={targets.map((t) => ({ label: t.title, checked: t.name === target.name, onSelect: () => router.replace(logsPath(t.name)) }))}
      tabs={<PillTabs tabs={logTabs} selected={tab} onChange={setTab} onCard={false} />}
    >
      {tab === 'file' ? (
        <FileLogs key={target.name} target={target} />
      ) : (
        <ProcessLogs key={target.name} target={target} names={processNames} />
      )}
    </ToolPage>
  );
}
