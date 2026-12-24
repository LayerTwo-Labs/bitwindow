/** The count of lines a log view keeps. */
export const maxLogLines = 1000;

/** The count of lines a process stream sends first. */
export const processTail = 100;

export const bitwindowLog = 'bitwindowd';

/** One log the logs page can show. */
export type LogTarget = { name: string; title: string };

/** The logs the page offers: BitWindow, Core, the enforcer, then each downloaded sidechain. */
export function logTargets(
  binaries: { name: string; displayName: string; chainLayer: number; slot: number; downloaded: boolean }[],
): LogTarget[] {
  const title = (name: string, fallback: string) => {
    const binary = binaries.find((b) => b.name === name);
    return `${binary?.displayName || fallback} Logs`;
  };
  const chains = binaries.filter((b) => b.chainLayer === 2 && b.slot > 0 && b.downloaded).sort((a, b) => a.slot - b.slot);
  return [
    { name: bitwindowLog, title: 'Bitwindow Logs' },
    { name: 'bitcoind', title: title('bitcoind', 'Bitcoin Core') },
    { name: 'enforcer', title: title('enforcer', 'Enforcer') },
    ...chains.map((b) => ({ name: b.name, title: `${b.displayName || b.name} Logs` })),
  ];
}

/** The path of the logs page of a binary. */
export function logsPath(name: string): string {
  return `/logs?name=${encodeURIComponent(name)}`;
}

/** True for a log line too frequent to show. */
export function isSpam(data: string): boolean {
  if (data.includes('tower_http::trace::on_response')) {
    return true;
  }
  if (data.includes('tower_http') && data.includes('registry')) {
    return true;
  }
  if (data.includes('Ripemd160') && data.includes('bip300301_enforcer')) {
    return true;
  }
  if (data.includes('listed') && data.includes('wallet utxos in') && data.includes('bip300301_enforcer')) {
    return true;
  }
  if (data.includes(': wallet sync complete in')) {
    return true;
  }
  if (data.includes('initial_sync:sync_to_tip:sync_blocks')) {
    if (data.includes('updated current chain tip')) {
      return true;
    }
    const start = data.indexOf('#') + 1;
    const end = data.indexOf(' ', start);
    if (start >= 0 && end > start) {
      const text = data.slice(start, end);
      const block = /^[+-]?\d+$/.test(text) ? Number(text) : null;
      if (block !== null && block % 1000 !== 0) {
        return true;
      }
    }
    return false;
  }
  return data.includes('rpc: fetch completed in');
}

const dartDateTime =
  /^([+-]?\d{4,6})-?(\d\d)-?(\d\d)(?:[ T](\d\d)(?::?(\d\d)(?::?(\d\d)(?:[.,](\d+))?)?)?( ?[zZ]| ?([-+])(\d\d)(?::?(\d\d))?)?)?$/;

/** Parses a date as Dart's DateTime.tryParse does, or returns null. */
export function tryParseDate(text: string): Date | null {
  const m = dartDateTime.exec(text);
  if (!m) {
    return null;
  }
  const [, y, mo, d, h = '0', mi = '0', s = '0', frac = '', zone, sign, zh = '0', zm = '0'] = m;
  const ms = Number(frac.slice(0, 3).padEnd(3, '0'));
  const parts = [Number(y), Number(mo) - 1, Number(d), Number(h), Number(mi), Number(s), ms] as const;
  if (Number(mo) < 1 || Number(mo) > 12 || Number(d) < 1 || Number(d) > 31) {
    return null;
  }
  if (!zone) {
    return new Date(...parts);
  }
  const offset = sign ? (sign === '-' ? -1 : 1) * (Number(zh) * 60 + Number(zm)) : 0;
  return new Date(Date.UTC(...parts) - offset * 60_000);
}

/** A file log line split into the timestamp in its first 20 characters and the rest. */
export function parseFileLine(line: string): { timestamp: Date | null; message: string } {
  const timestamp = line.length > 20 ? tryParseDate(line.slice(0, 20)) : null;
  return { timestamp, message: timestamp ? line.slice(20) : line };
}

const leadingTimestamp = /^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:?\d{2})?\s*/;

/** The line without the timestamp that a daemon puts in front of it. */
export function stripLogTimestamp(line: string): string {
  return line.replace(leadingTimestamp, '');
}

const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/** The local day and clock of a log time, such as "Today 21:37" or "Oct 31 21:37". */
export function logTime(time: Date, now: Date = new Date()): string {
  const pad = (n: number) => String(n).padStart(2, '0');
  const sameDay = (a: Date, b: Date) =>
    a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
  const yesterday = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1);
  let day: string;
  if (sameDay(time, now)) {
    day = 'Today';
  } else if (sameDay(time, yesterday)) {
    day = 'Yesterday';
  } else {
    day = `${months[time.getMonth()]} ${time.getDate()}${time.getFullYear() === now.getFullYear() ? '' : ` ${time.getFullYear()}`}`;
  }
  return `${day} ${pad(time.getHours())}:${pad(time.getMinutes())}`;
}

export type AnsiSpan = { text: string; color: string | null; bold: boolean };

const ansiColors: Record<string, string | null> = {
  '30': 'black',
  '31': 'red',
  '32': 'green',
  '33': 'yellow',
  '34': 'blue',
  '35': 'purple',
  '36': 'cyan',
  '37': null,
};

const ansiCode = new RegExp(`${String.fromCharCode(27)}\\[([0-9;]*)m`, 'g');

/** Splits a line at its ANSI color codes into styled spans. A null color is the text color. */
export function parseAnsi(input: string): AnsiSpan[] {
  const text = input.replace(/^flutter: /, '');
  const spans: AnsiSpan[] = [];
  let color: string | null = null;
  let bold = false;
  let last = 0;
  for (const match of text.matchAll(ansiCode)) {
    if (match.index > last) {
      spans.push({ text: text.slice(last, match.index), color, bold });
    }
    for (const code of match[1].split(';')) {
      if (code === '0') {
        color = null;
        bold = false;
      } else if (code === '1') {
        bold = true;
      } else if (code in ansiColors) {
        color = ansiColors[code];
      }
    }
    last = match.index + match[0].length;
  }
  if (last < text.length) {
    spans.push({ text: text.slice(last), color, bold });
  }
  return spans;
}

/** The kept lines of a file log after a batch from the stream. */
export function addFileLines(kept: string[], lines: string[], shrank: boolean): string[] {
  const fresh = lines.map((l) => l.trim()).filter((l) => l !== '' && !isSpam(l));
  const next = shrank ? fresh : [...kept, ...fresh];
  return next.length > maxLogLines ? next.slice(next.length - maxLogLines) : next;
}

/** One line of process output. */
export type ProcessLine = { key: string; timestamp: Date; message: string; stderr: boolean };

/** The kept process lines after a batch, in time order. */
export function addProcessLines(kept: ProcessLine[], lines: ProcessLine[]): ProcessLine[] {
  const next = [...kept, ...lines].sort((a, b) => a.timestamp.getTime() - b.timestamp.getTime());
  return next.length > maxLogLines ? next.slice(next.length - maxLogLines) : next;
}
