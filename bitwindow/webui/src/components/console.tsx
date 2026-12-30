'use client';

import { Code, ConnectError, createClient } from '@connectrpc/connect';
import { errorFromJson } from '@connectrpc/connect/protocol-connect';
import { type KeyboardEvent, useEffect, useMemo, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Console, ConsoleCard } from '@/components/modern/console';
import { ToolPage } from '@/components/modern/page';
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
import { useBinaries } from '@/lib/queries';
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

/** Posts an enforcer call to the enforcer bridge of drivechaind as Connect JSON. */
async function callEnforcer(method: string, body: string, onUnauthenticated: () => Promise<void>): Promise<string> {
  const headers: Record<string, string> = { 'Content-Type': 'application/json', 'Connect-Protocol-Version': '1' };
  const token = readSession()?.drivechaind;
  if (token) {
    headers.Authorization = `Bearer ${token}`;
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
    await onUnauthenticated();
  }
  throw err;
}

/** The CLIs of the console: bitcoin-cli, one per downloaded sidechain, and enforcer-cli. */
function useConsoleServices() {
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
    const bitcoin: ConsoleService = {
      name: 'bitcoin-cli',
      commands: ['bitcoin-cli', ...(commands['bitcoin-cli'] ?? [])],
      execute: async (command, args) => {
        const call = coreCall(command === 'bitcoin-cli' ? args : [command, ...args]);
        return resultText((await orchestrator.coreRawCall(call)).resultJson);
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
          const res = await client.callRaw({ method: argv[0], paramsJson: paramsJson(argv.slice(1)) });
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
        const text = await callEnforcer(call.method, call.body, signOut);
        return text.trim() === '' ? '' : indentJson(text);
      },
    };
    return [bitcoin, ...chains, enforcer];
  }, [commands, downloaded, orchestrator, signOut, transport]);

  const loading = useRef(false);
  const loadCommands = async () => {
    const missing = [
      ...(commands['bitcoin-cli'] ? [] : [{ name: 'bitcoin-cli', binary: null }]),
      ...downloaded.filter(({ cli }) => !commands[cli]).map(({ binary, cli }) => ({ name: cli, binary })),
    ];
    if (loading.current || missing.length === 0) {
      return;
    }
    loading.current = true;
    const lists = await Promise.all(
      missing.map(({ name, binary }) =>
        (binary === null
          ? orchestrator.coreRawCall({ method: 'help', paramsJson: '' }).then((res) => parseHelp(resultText(res.resultJson)))
          : createClient(sidechainServices[binary] as typeof ThunderService, transport)
              .callRaw({ method: 'openapi_schema', paramsJson: '' })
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

  const latest = useRef(loadCommands);
  latest.current = loadCommands;
  const offered = downloaded.map((d) => d.cli).join(',');
  // biome-ignore lint/correctness/useExhaustiveDependencies: each new CLI loads its commands.
  useEffect(() => {
    void latest.current();
  }, [offered]);

  return { services, loadCommands };
}

/** The Console page: the console of the CLIs in a card. */
export function ConsolePage() {
  return (
    <ToolPage title="Console">
      <ConsoleCard>
        <ConsoleView />
      </ConsoleCard>
    </ToolPage>
  );
}

let nextEntryId = 0;

/** The console of the CLIs: the results over a command line with history and completion. */
export function ConsoleView() {
  const { services, loadCommands } = useConsoleServices();
  const phone = usePhone();
  const [text, setText] = useState('');
  const [entries, setEntries] = useState<ConsoleEntry[]>([]);
  const [history, setHistory] = useState<string[]>([]);
  const [historyIndex, setHistoryIndex] = useState(-1);
  const [historySeed, setHistorySeed] = useState('');
  const [suggestions, setSuggestions] = useState<Completion[]>([]);
  const [sticky, setSticky] = useState<ConsoleService | null>(null);
  const field = useRef<HTMLDivElement>(null);
  const input = () => field.current?.querySelector('input') ?? null;

  const stickyService = sticky ? (services.find((s) => s.name === sticky.name) ?? null) : null;
  const allCommands = useMemo(
    () => services.flatMap((service) => service.commands.map((command) => ({ command, service }))),
    [services],
  );

  const submit = async () => {
    input()?.focus();
    const line = text.trim();
    if (line === '') {
      return;
    }
    const { command, args } = splitCommand(line);
    const service = determineService(services, stickyService, command);
    const requestId = String(nextEntryId++);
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
    } catch (err) {
      const message = err instanceof ConnectError ? errorText(err) : err instanceof Error ? err.message : String(err);
      entry = { timestamp: new Date(), content: `Error: ${message}`, type: 'error', requestId };
    }
    void loadCommands();
    setEntries((all) => {
      const at = all.findIndex((e) => e.requestId === requestId && e.type === 'command');
      const next = [...all];
      next.splice(at === -1 ? next.length : at + 1, 0, { ...entry, id: nextEntryId++ });
      return next;
    });
  };

  const setLine = (value: string) => {
    setText(value);
    requestAnimationFrame(() => input()?.setSelectionRange(value.length, value.length));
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
    input()?.focus();
  };

  const onKeyDown = (e: KeyboardEvent<HTMLDivElement>) => {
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

  return (
    <Console
      entries={entries}
      commands={allCommands}
      suggestions={suggestions}
      onCommand={accept}
      showServices={services.length > 1}
      service={determineService(services, stickyService, firstWord(text)).name}
      value={text}
      onChange={(value) => {
        setText(value);
        setHistoryIndex(-1);
        setSuggestions(matchCompletions(allCommands, value));
      }}
      onKeyDown={onKeyDown}
      onRun={() => void submit()}
      field={field}
      phone={phone}
    />
  );
}
