/** One CLI the console offers: its name, the commands it completes, and how it runs a command. */
export type ConsoleService = {
  name: string;
  commands: string[];
  execute: (command: string, args: string[]) => Promise<string>;
};

export type EntryType = 'command' | 'response' | 'error';

export type ConsoleEntry = { id: number; timestamp: Date; content: string; type: EntryType; requestId: string };

export type Completion = { command: string; service: ConsoleService };

export const maxSuggestions = 40;

/**
 * Splits console input into arguments. A quote groups words and keeps the other quote character.
 * An unquoted `{` or `[` starts a JSON span that runs to its matching closer, or to the end if it has none.
 * A quoted argument that reads as a JSON number, boolean or null comes back as a JSON string, so it stays text.
 */
export function parseConsoleArgs(text: string): string[] {
  const args: string[] = [];
  let buffer = '';
  let started = false;
  let onlyQuoted = false;
  let quote: string | null = null;
  const push = () => {
    args.push(onlyQuoted && isJsonScalar(buffer) ? JSON.stringify(buffer) : buffer);
    buffer = '';
    started = false;
  };
  for (let i = 0; i < text.length; i++) {
    const char = text[i];
    if (char === '\\' && i + 1 < text.length && (text[i + 1] === '"' || text[i + 1] === "'")) {
      buffer += text[i + 1];
      onlyQuoted = false;
      started = true;
      i++;
    } else if (quote !== null) {
      if (char === quote) {
        quote = null;
      } else {
        buffer += char;
      }
    } else if (char === '"' || char === "'") {
      onlyQuoted = !started || onlyQuoted;
      quote = char;
      started = true;
    } else if (char === '{' || char === '[') {
      const end = jsonSpanEnd(text, i);
      onlyQuoted = false;
      if (end < 0) {
        buffer += text.slice(i).trimEnd();
        push();
        return args;
      }
      buffer += text.slice(i, end + 1);
      started = true;
      i = end;
    } else if (char.trim() === '') {
      if (started) {
        push();
      }
    } else {
      buffer += char;
      onlyQuoted = false;
      started = true;
    }
  }
  if (started) {
    push();
  }
  return args;
}

function isJsonScalar(text: string): boolean {
  try {
    const value: unknown = JSON.parse(text);
    return value === null || typeof value !== 'object';
  } catch {
    return false;
  }
}

function jsonSpanEnd(text: string, start: number): number {
  let depth = 0;
  let inString = false;
  for (let j = start; j < text.length; j++) {
    const char = text[j];
    if (inString) {
      if (char === '\\') {
        j++;
      } else if (char === '"') {
        inString = false;
      }
    } else if (char === '"') {
      inString = true;
    } else if (char === '{' || char === '[') {
      depth++;
    } else if (char === '}' || char === ']') {
      depth--;
      if (depth === 0) {
        return j;
      }
    }
  }
  return -1;
}

/** Splits a console line into the command and its arguments. */
export function splitCommand(text: string): { command: string; args: string[] } {
  const trimmed = text.trim();
  const space = trimmed.search(/\s/);
  if (space === -1) {
    return { command: trimmed, args: [] };
  }
  return { command: trimmed.slice(0, space), args: parseConsoleArgs(trimmed.slice(space + 1)) };
}

/** The first word of a console line. */
export function firstWord(text: string): string {
  const trimmed = text.trim();
  const space = trimmed.indexOf(' ');
  return space === -1 ? trimmed : trimmed.slice(0, space);
}

/**
 * Reads command names out of a `help` listing: Bitcoin Core's unindented lines, or the
 * indented ones under a Go or Rust CLI's `COMMANDS:` header.
 */
export function parseHelp(out: string): string[] {
  const names = new Set<string>();
  const sectionHeader = /^[A-Za-z][A-Za-z ]*:$/;
  const commandName = /^[a-z][a-z0-9_-]*$/;
  let inCommandSection = false;
  let commandIndent: number | null = null;
  for (const raw of out.split('\n')) {
    const line = raw.trimEnd();
    if (line === '' || line.startsWith('==')) {
      continue;
    }
    const trimmed = line.trim();
    if (sectionHeader.test(trimmed)) {
      inCommandSection = trimmed.toLowerCase() === 'commands:';
      commandIndent = null;
      continue;
    }
    if (line.startsWith(' ') && !inCommandSection) {
      continue;
    }
    if (inCommandSection) {
      const indent = line.length - line.trimStart().length;
      commandIndent ??= indent;
      if (indent > commandIndent) {
        continue;
      }
    }
    const token = trimmed.split(/\s+/)[0];
    if (commandName.test(token)) {
      names.add(token);
    }
  }
  return [...names].sort();
}

/** The service that publishes the command, or null when none does. */
function publisherOf(services: ConsoleService[], command: string): ConsoleService | null {
  return services.find((s) => s.commands.includes(command)) ?? null;
}

/**
 * The service a typed command runs on. Two CLIs can publish the same name, such as help,
 * so the one the user last used answers for it.
 */
export function determineService(services: ConsoleService[], sticky: ConsoleService | null, command: string): ConsoleService {
  if (sticky?.commands.includes(command)) {
    return sticky;
  }
  return publisherOf(services, command) ?? sticky ?? services[0];
}

/** History entries that hold the seed, oldest first, each one only once. */
export function historyMatches(history: string[], seed: string): string[] {
  const lower = seed.toLowerCase();
  const seen = new Set<string>();
  const newestFirst: string[] = [];
  for (let i = history.length - 1; i >= 0; i--) {
    const entry = history[i];
    if (lower !== '' && !entry.toLowerCase().includes(lower)) {
      continue;
    }
    if (!seen.has(entry)) {
      seen.add(entry);
      newestFirst.push(entry);
    }
  }
  return newestFirst.reverse();
}

/** Commands that match what the user typed, whole-prefix matches first. Only the first word completes. */
export function matchCompletions(all: Completion[], text: string): Completion[] {
  if (text.includes(' ')) {
    return [];
  }
  const term = text.trim().toLowerCase();
  if (term === '') {
    return [];
  }
  const starts: Completion[] = [];
  const holds: Completion[] = [];
  for (const completion of all) {
    const lower = completion.command.toLowerCase();
    if (lower === term) {
      continue;
    }
    if (lower.startsWith(term)) {
      starts.push(completion);
    } else if (lower.includes(term)) {
      holds.push(completion);
    }
  }
  return [...starts, ...holds].slice(0, maxSuggestions);
}

/** A JSON-RPC parameter from one console argument: the JSON value it holds, else the text. */
export function argValue(arg: string): unknown {
  try {
    return JSON.parse(arg);
  } catch {
    return arg;
  }
}

/** The params JSON of a JSON-RPC call, or '' for no params. */
export function paramsJson(args: string[]): string {
  return args.length === 0 ? '' : JSON.stringify(args.map(argValue));
}

export type CoreCall = { method: string; paramsJson: string; wallet: string };

/** The Core call of a bitcoin-cli argv. It takes the -named and -rpcwallet options of bitcoin-cli. */
export function coreCall(argv: string[]): CoreCall {
  let named = false;
  let wallet = '';
  let i = 0;
  for (; i < argv.length && argv[i].startsWith('-'); i++) {
    const option = argv[i];
    if (option === '-named') {
      named = true;
    } else if (option.startsWith('-rpcwallet=')) {
      wallet = option.slice('-rpcwallet='.length);
    } else {
      throw new Error(`error: the web console does not take the option ${option}`);
    }
  }
  const method = argv[i];
  if (method === undefined) {
    throw new Error('error: too few parameters');
  }
  const rest = argv.slice(i + 1);
  if (!named) {
    return { method, paramsJson: paramsJson(rest), wallet };
  }
  const params: Record<string, unknown> = {};
  for (const arg of rest) {
    const eq = arg.indexOf('=');
    if (eq <= 0) {
      throw new Error(`error: no '=' in named argument '${arg}'`);
    }
    params[arg.slice(0, eq)] = argValue(arg.slice(eq + 1));
  }
  return { method, paramsJson: rest.length === 0 ? '' : JSON.stringify(params), wallet };
}

/**
 * The text of a JSON-RPC result as bitcoin-cli prints it: a string without quotes, null as nothing,
 * and other JSON indented by two spaces with its number literals kept.
 */
export function resultText(json: string): string {
  let value: unknown;
  try {
    value = JSON.parse(json);
  } catch {
    return json;
  }
  if (value === null) {
    return '';
  }
  if (typeof value === 'string') {
    return value;
  }
  return indentJson(json);
}

/** Indents valid JSON text by two spaces, and keeps each literal as it is. */
export function indentJson(json: string): string {
  let out = '';
  let depth = 0;
  let inString = false;
  const newline = () => `\n${'  '.repeat(depth)}`;
  for (let i = 0; i < json.length; i++) {
    const char = json[i];
    if (inString) {
      out += char;
      if (char === '\\') {
        out += json[++i];
      } else if (char === '"') {
        inString = false;
      }
      continue;
    }
    if (char.trim() === '') {
      continue;
    }
    if (char === '"') {
      inString = true;
      out += char;
    } else if (char === '{' || char === '[') {
      const close = char === '{' ? '}' : ']';
      let j = i + 1;
      while (j < json.length && json[j].trim() === '') {
        j++;
      }
      if (json[j] === close) {
        out += char + close;
        i = j;
      } else {
        depth++;
        out += char + newline();
      }
    } else if (char === '}' || char === ']') {
      depth--;
      out += newline() + char;
    } else if (char === ',') {
      out += `,${newline()}`;
    } else if (char === ':') {
      out += ': ';
    } else {
      out += char;
    }
  }
  return out;
}

/** "HH:mm:ss" of the local clock. */
export function consoleTime(date: Date): string {
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${pad(date.getHours())}:${pad(date.getMinutes())}:${pad(date.getSeconds())}`;
}

/** The enforcer methods enforcer-cli completes. */
export const enforcerMethods = [
  'cusf.crypto.v1.CryptoService/HmacSha512',
  'cusf.crypto.v1.CryptoService/Ripemd160',
  'cusf.crypto.v1.CryptoService/Secp256k1SecretKeyToPublicKey',
  'cusf.crypto.v1.CryptoService/Secp256k1Sign',
  'cusf.crypto.v1.CryptoService/Secp256k1Verify',
  'cusf.mainchain.v1.ValidatorService/GetBlockHeaderInfo',
  'cusf.mainchain.v1.ValidatorService/GetBlockInfo',
  'cusf.mainchain.v1.ValidatorService/GetBmmHStarCommitment',
  'cusf.mainchain.v1.ValidatorService/GetChainInfo',
  'cusf.mainchain.v1.ValidatorService/GetChainTip',
  'cusf.mainchain.v1.ValidatorService/GetCoinbasePSBT',
  'cusf.mainchain.v1.ValidatorService/GetCtip',
  'cusf.mainchain.v1.ValidatorService/GetSidechainProposals',
  'cusf.mainchain.v1.ValidatorService/GetSidechains',
  'cusf.mainchain.v1.ValidatorService/GetTwoWayPegData',
  'cusf.mainchain.v1.ValidatorService/SubscribeEvents',
];

/** The enforcer method and JSON body of an enforcer-cli line, or null for the usage text. */
export function enforcerCall(command: string, args: string[]): { method: string; body: string } | null {
  let method = command;
  let rest = args;
  if (command === 'enforcer-cli') {
    if (args.length === 0) {
      return null;
    }
    method = args[0];
    rest = args.slice(1);
  }
  return { method, body: rest.length === 0 ? '{}' : rest.join(' ') };
}

export const enforcerUsage = 'usage: enforcer-cli <Service/Method> [json_body]';

/** The CLI of each sidechain binary that has one, in the order the console lists them. */
export const sidechainClis: { binary: string; cli: string }[] = [
  { binary: 'thunder', cli: 'thunder-cli' },
  { binary: 'truthcoin', cli: 'truthcoin-cli' },
  { binary: 'photon', cli: 'photon-cli' },
  { binary: 'bitnames', cli: 'bitnames-cli' },
  { binary: 'bitassets', cli: 'bitassets-cli' },
  { binary: 'coinshift', cli: 'coinshift-cli' },
  { binary: 'zside', cli: 'thunder-orchard-cli' },
];

/** The method names of a sidechain openapi_schema result. */
export function schemaMethods(json: string): string[] {
  const schema = JSON.parse(json) as { paths?: Record<string, unknown> };
  return Object.keys(schema.paths ?? {}).sort();
}
