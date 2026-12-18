'use client';

import { Code, ConnectError, createClient } from '@connectrpc/connect';
import { errorFromJson } from '@connectrpc/connect/protocol-connect';
import { type KeyboardEvent, type RefObject, useEffect, useMemo, useRef, useState } from 'react';
import { CaretRightIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { Card, cx, FieldLabel, TextInput } from '@/components/ui';
import { encodeWalletPassword, walletPasswordHeader, withWalletPassword } from '@/components/wallet-password';
import { BitAssetsService } from '@/gen/bitassets/v1/bitassets_pb';
import { BitnamesService } from '@/gen/bitnames/v1/bitnames_pb';
import { CoinShiftService } from '@/gen/coinshift/v1/coinshift_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { PhotonService } from '@/gen/photon/v1/photon_pb';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';
import { ZSideService } from '@/gen/zside/v1/zside_pb';
import {
  type Completion,
  type ConsoleEntry,
  type ConsoleService,
  consoleTime,
  coreCall,
  determineService,
  enforcerCall,
  enforcerMethods,
  enforcerUsage,
  firstWord,
  historyMatches,
  indentJson,
  matchCompletions,
  paramsJson,
  parseHelp,
  resultText,
  schemaMethods,
  sidechainClis,
  splitCommand,
} from '@/lib/console';
import { usePhone } from '@/lib/phone';
import { useBinaries, useWalletStatus } from '@/lib/queries';
import { useClient, useDrivechaindTransport, useSignOut } from '@/lib/rpc';
import { readSession } from '@/lib/token';

const sidechainServices = {
  thunder: ThunderService,
  truthcoin: TruthcoinService,
  photon: PhotonService,
  bitnames: BitnamesService,
  bitassets: BitAssetsService,
  coinshift: CoinShiftService,
  zside: ZSideService,
} as const;

type SidechainBinary = keyof typeof sidechainServices;

/** True when the gate refused the call for its wallet password or session. */
function refusedByGate(err: unknown): boolean {
  const code = ConnectError.from(err).code;
  return code === Code.PermissionDenied || code === Code.FailedPrecondition || code === Code.Unauthenticated;
}

/** Posts an enforcer call to the enforcer bridge of drivechaind as Connect JSON. */
async function callEnforcer(method: string, body: string, password: string, onUnauthenticated: () => void): Promise<string> {
  const headers: Record<string, string> = { 'Content-Type': 'application/json', 'Connect-Protocol-Version': '1' };
  const token = readSession()?.drivechaind;
  if (token) {
    headers.Authorization = `Bearer ${token}`;
  }
  if (password) {
    headers[walletPasswordHeader] = encodeWalletPassword(password);
  }
  const res = await fetch(`/${method}`, { method: 'POST', headers, body, credentials: 'omit', referrerPolicy: 'no-referrer' });
  const text = await res.text();
  if (res.ok) {
    return text;
  }
  const fallback = new ConnectError(text === '' ? `HTTP ${res.status}` : text, Code.Unknown);
  let err = fallback;
  try {
    err = errorFromJson(JSON.parse(text), res.headers, fallback);
  } catch {}
  if (err.code === Code.Unauthenticated) {
    onUnauthenticated();
  }
  throw err;
}

/** The CLIs of the console: bitcoin-cli, one per downloaded sidechain, and enforcer-cli. */
function useConsoleServices(password: RefObject<string>) {
  const orchestrator = useClient(OrchestratorService);
  const transport = useDrivechaindTransport();
  const signOut = useSignOut();
  const binaries = useBinaries().data;
  const [commands, setCommands] = useState<Record<string, string[]>>({});
  const downloaded = useMemo(
    () =>
      sidechainClis.filter((c) => binaries?.some((b) => b.name === c.binary && b.downloaded)) as {
        binary: SidechainBinary;
        cli: string;
      }[],
    [binaries],
  );

  const services = useMemo<ConsoleService[]>(() => {
    const options = () => withWalletPassword(password.current);
    const bitcoin: ConsoleService = {
      name: 'bitcoin-cli',
      commands: ['bitcoin-cli', ...(commands['bitcoin-cli'] ?? [])],
      execute: async (command, args) => {
        const call = coreCall(command === 'bitcoin-cli' ? args : [command, ...args]);
        return resultText((await orchestrator.coreRawCall(call, options())).resultJson);
      },
    };
    const chains = downloaded.map<ConsoleService>(({ binary, cli }) => {
      const client = createClient(sidechainServices[binary] as typeof ThunderService, transport);
      return {
        name: cli,
        commands: [cli, ...(commands[cli] ?? [])],
        execute: async (command, args) => {
          const argv = command === cli ? args : [command, ...args];
          if (argv.length === 0) {
            throw new Error(`usage: ${cli} <method> [params]`);
          }
          const res = await client.callRaw({ method: argv[0], paramsJson: paramsJson(argv.slice(1)) }, options());
          return resultText(res.resultJson);
        },
      };
    });
    const enforcer: ConsoleService = {
      name: 'enforcer-cli',
      commands: ['enforcer-cli', ...enforcerMethods],
      execute: async (command, args) => {
        const call = enforcerCall(command, args);
        if (!call) {
          return enforcerUsage;
        }
        const text = await callEnforcer(call.method, call.body, password.current, () => {
          void signOut().catch(() => {});
        });
        return text.trim() === '' ? '' : indentJson(text);
      },
    };
    return [bitcoin, ...chains, enforcer];
  }, [commands, downloaded, orchestrator, password, signOut, transport]);

  const loading = useRef(false);
  const loadCommands = async (key: string) => {
    const missing = [
      ...(commands['bitcoin-cli'] ? [] : [{ name: 'bitcoin-cli', binary: null }]),
      ...downloaded.filter(({ cli }) => !commands[cli]).map(({ binary, cli }) => ({ name: cli, binary })),
    ];
    if (loading.current || missing.length === 0) {
      return;
    }
    loading.current = true;
    const options = withWalletPassword(key);
    const lists = await Promise.all(
      missing.map(({ name, binary }) =>
        (binary === null
          ? orchestrator.coreRawCall({ method: 'help', paramsJson: '' }, options).then((res) => parseHelp(resultText(res.resultJson)))
          : createClient(sidechainServices[binary] as typeof ThunderService, transport)
              .callRaw({ method: 'openapi_schema', paramsJson: '' }, options)
              .then((res) => schemaMethods(res.resultJson))
        ).then(
          (list) => [[name, list] as const],
          () => [],
        ),
      ),
    );
    loading.current = false;
    setCommands((all) => ({ ...all, ...Object.fromEntries(lists.flat()) }));
  };

  return { services, loadCommands };
}

/** The console of the CLIs: an output list over a command line with history and completion. */
export function ConsolePage() {
  return (
    <Card className="flex min-h-0 flex-1 flex-col overflow-hidden">
      <ConsoleView />
    </Card>
  );
}

let nextEntryId = 0;

export function ConsoleView() {
  const encrypted = useWalletStatus().data?.encrypted === true;
  const [password, setPassword] = useState('');
  const passwordRef = useRef(password);
  passwordRef.current = password;
  const { services, loadCommands } = useConsoleServices(passwordRef);
  const phone = usePhone();
  const [text, setText] = useState('');
  const [entries, setEntries] = useState<ConsoleEntry[]>([]);
  const [history, setHistory] = useState<string[]>([]);
  const [historyIndex, setHistoryIndex] = useState(-1);
  const [historySeed, setHistorySeed] = useState('');
  const [suggestions, setSuggestions] = useState<Completion[]>([]);
  const [sticky, setSticky] = useState<ConsoleService | null>(null);
  const input = useRef<HTMLInputElement>(null);
  const output = useRef<HTMLDivElement>(null);

  const stickyService = sticky ? (services.find((s) => s.name === sticky.name) ?? null) : null;
  const allCommands = useMemo(
    () => services.flatMap((service) => service.commands.map((command) => ({ command, service }))),
    [services],
  );

  useEffect(() => {
    if (entries.length === 0) {
      return;
    }
    const el = output.current;
    el?.scrollTo?.({ top: el.scrollHeight, behavior: 'smooth' });
  }, [entries]);

  const submit = async () => {
    input.current?.focus();
    const line = text.trim();
    if (line === '') {
      return;
    }
    const { command, args } = splitCommand(line);
    const service = determineService(services, stickyService, command);
    const requestId = String(nextEntryId++);
    const key = passwordRef.current;
    setEntries((all) => [...all, { id: nextEntryId++, timestamp: new Date(), content: line, type: 'command', requestId }]);
    setHistory((all) => [...all, line]);
    setHistoryIndex(-1);
    setHistorySeed('');
    setSuggestions([]);
    setText('');
    setSticky(service);

    let entry: Omit<ConsoleEntry, 'id'>;
    try {
      const response = await service.execute(command, args);
      entry = { timestamp: new Date(), content: response, type: 'response', requestId };
      void loadCommands(key);
    } catch (err) {
      const message = err instanceof ConnectError ? errorText(err) : err instanceof Error ? err.message : String(err);
      entry = { timestamp: new Date(), content: `Error: ${message}`, type: 'error', requestId };
      if (!refusedByGate(err)) {
        void loadCommands(key);
      }
    }
    setEntries((all) => {
      const at = all.findIndex((e) => e.requestId === requestId && e.type === 'command');
      const next = [...all];
      next.splice(at === -1 ? next.length : at + 1, 0, { ...entry, id: nextEntryId++ });
      return next;
    });
  };

  const setLine = (value: string) => {
    setText(value);
    requestAnimationFrame(() => input.current?.setSelectionRange(value.length, value.length));
  };

  const stepHistory = (step: number) => {
    const seed = historyIndex === -1 ? text.trim() : historySeed;
    if (historyIndex === -1) {
      setHistorySeed(seed);
    }
    const matches = historyMatches(history, seed);
    if (matches.length === 0) {
      return;
    }
    const from = historyIndex === -1 ? matches.length : historyIndex;
    const next = from + step;
    setSuggestions([]);
    if (next >= matches.length) {
      setHistoryIndex(-1);
      setLine(seed);
      return;
    }
    const index = Math.max(next, 0);
    setHistoryIndex(index);
    setLine(matches[index]);
  };

  const accept = (completion: Completion) => {
    setLine(`${completion.command} `);
    setSuggestions([]);
    setSticky(completion.service);
    input.current?.focus();
  };

  const onKeyDown = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key === 'ArrowUp') {
      e.preventDefault();
      stepHistory(-1);
    } else if (e.key === 'ArrowDown') {
      e.preventDefault();
      stepHistory(1);
    } else if (e.key === 'Tab' && suggestions.length > 0) {
      e.preventDefault();
      accept(suggestions[0]);
    } else if (e.key === 'Escape' && suggestions.length > 0) {
      e.preventDefault();
      setSuggestions([]);
    } else if (e.key === 'Enter') {
      e.preventDefault();
      void submit();
    }
  };

  const hasResponse = (requestId: string) => entries.some((e) => e.requestId === requestId && e.type !== 'command');
  const prompt = determineService(services, stickyService, firstWord(text)).name;

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div ref={output} role="log" aria-label="Console output" className="min-h-0 flex-1 overflow-y-auto bg-canvas p-4">
        {entries.map((entry) => (
          <div
            key={entry.id}
            className={cx('ml-4 border-l-2 border-accent/30 py-1', entry.type === 'command' && 'mt-4 first:mt-0')}
          >
            {phone && entry.type !== 'command' ? (
              <EntryText entry={entry} className="pl-2" />
            ) : (
              <div className="flex items-start gap-2 pl-2">
                <span className="shrink-0 font-mono text-[13px] leading-5 text-ink-2">{consoleTime(entry.timestamp)}</span>
                <span className="flex h-5 w-4 shrink-0 items-center justify-center">
                  {entry.type === 'command' &&
                    (hasResponse(entry.requestId) ? (
                      <CaretRightIcon size={12} className="text-ink-2" />
                    ) : (
                      <span
                        role="status"
                        aria-label="Running"
                        className="h-3 w-3 animate-spin rounded-full border border-accent border-t-transparent"
                      />
                    ))}
                </span>
                <EntryText entry={entry} className="min-w-0 flex-1" />
              </div>
            )}
          </div>
        ))}
      </div>
      <div className="flex shrink-0 flex-col gap-1 border-t border-line bg-canvas p-3">
        {suggestions.length > 0 && (
          <div
            role="listbox"
            aria-label="Command suggestions"
            className="max-h-40 overflow-y-auto rounded-control border border-line bg-surface"
          >
            {suggestions.map((completion, i) => (
              <button
                key={`${completion.service.name}/${completion.command}`}
                type="button"
                role="option"
                aria-selected={i === 0}
                onMouseDown={(e) => e.preventDefault()}
                onClick={() => accept(completion)}
                className={cx(
                  'flex min-h-8 w-full items-center gap-2 px-2 py-1 text-left font-mono text-[12px] hover:bg-canvas',
                  i === 0 && 'bg-accent/10',
                )}
              >
                <span className="min-w-0 truncate">{completion.command}</span>
                {services.length > 1 && (
                  <span className="shrink-0 rounded-small border border-line px-1 text-ink-2">{completion.service.name}</span>
                )}
                <span className="flex-1" />
                {i === 0 && <span className="shrink-0 text-ink-2">tab</span>}
              </button>
            ))}
          </div>
        )}
        <div className="flex flex-col gap-2 sm:flex-row sm:items-end">
          {encrypted && (
            <div className="sm:w-[220px]">
              <FieldLabel htmlFor="console-password">Wallet password</FieldLabel>
              <TextInput
                id="console-password"
                type="password"
                autoComplete="off"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
              />
            </div>
          )}
          <TextInput
            ref={input}
            aria-label="Command"
            autoFocus
            autoCapitalize="off"
            autoCorrect="off"
            enterKeyHint="send"
            className="min-w-0 flex-1 font-mono"
            value={text}
            onChange={(e) => {
              setText(e.target.value);
              setHistoryIndex(-1);
              setSuggestions(matchCompletions(allCommands, e.target.value));
            }}
            onKeyDown={onKeyDown}
            leading={
              <span className="flex max-w-[150px] shrink-0 items-center gap-2 pl-3 font-mono text-[13px]">
                <span className="truncate text-ink-2">{prompt}</span>
                <span>&gt;</span>
              </span>
            }
          />
        </div>
      </div>
    </div>
  );
}

function EntryText({ entry, className }: { entry: ConsoleEntry; className?: string }) {
  return (
    <pre
      className={cx(
        'font-mono text-[13px] leading-5 whitespace-pre-wrap select-text [overflow-wrap:anywhere]',
        entry.type === 'command' && 'text-accent',
        entry.type === 'response' && 'text-ink',
        entry.type === 'error' && 'text-negative',
        className,
      )}
    >
      {entry.content}
    </pre>
  );
}
