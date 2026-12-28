const coin = 100_000_000n;

function toBig(sats: bigint | number): bigint {
  return typeof sats === 'bigint' ? sats : BigInt(Math.round(sats));
}

/** "1.5000,0000", or "1.5000,0000 ECX" with a unit. */
export function formatCoin(sats: bigint | number, unit?: string): string {
  const value = toBig(sats);
  const negative = value < 0n;
  const abs = negative ? -value : value;
  const fraction = (abs % coin).toString().padStart(8, '0');
  const text = `${negative ? '-' : ''}${abs / coin}.${fraction.slice(0, 4)},${fraction.slice(4)}`;
  return unit ? `${text} ${unit}` : text;
}

/** "+0.5000,0000" for a gain, "-0.2500,0000" for a loss. */
export function formatSignedCoin(sats: bigint | number, unit?: string): string {
  const value = toBig(sats);
  return value > 0n ? `+${formatCoin(value, unit)}` : formatCoin(value, unit);
}

/** "150 000 000". */
export function groupThousands(value: bigint | number): string {
  const big = toBig(value);
  const negative = big < 0n;
  const digits = (negative ? -big : big).toString();
  const grouped = digits.replace(/\B(?=(\d{3})+(?!\d))/g, ' ');
  return negative ? `-${grouped}` : grouped;
}

/** "150 000 000 szats". */
export function formatSubunits(sats: bigint | number, subunit: string): string {
  return `${groupThousands(sats)} ${subunit}`;
}

/** Sats of a typed coin amount such as "0.25", or null when the text is no amount. */
export function parseCoin(text: string): bigint | null {
  const match = /^(\d*)(?:\.(\d{0,8}))?$/.exec(text.trim().replace(/[ ,]/g, ''));
  if (!match || (match[1] === '' && (match[2] ?? '') === '')) {
    return null;
  }
  return BigInt(match[1] || '0') * coin + BigInt((match[2] ?? '').padEnd(8, '0'));
}

/** Plain decimal text of sats, such as "0.25", for an input field. */
export function coinInputText(sats: bigint): string {
  const fraction = (sats % coin).toString().padStart(8, '0').replace(/0+$/, '');
  return fraction ? `${sats / coin}.${fraction}` : `${sats / coin}`;
}

/** "7c1e…9f03". */
export function shortId(id: string, keep = 4): string {
  return id.length <= keep * 2 + 1 ? id : `${id.slice(0, keep)}…${id.slice(-keep)}`;
}

/** "ecash:qp3w…k8v2". */
export function shortAddress(address: string, head = 10, tail = 4): string {
  return address.length <= head + tail + 1 ? address : `${address.slice(0, head)}…${address.slice(-tail)}`;
}

export function confirmationsText(confirmations: number): string {
  return `${groupThousands(confirmations)} confirmation${confirmations === 1 ? '' : 's'}`;
}

const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

const pad = (n: number) => n.toString().padStart(2, '0');

/** The local day of date: "Today", "Yesterday", "Oct 31", or "Oct 31 2025" in another year. */
export function formatDay(date: Date, now = new Date()): string {
  const day = new Date(date.getFullYear(), date.getMonth(), date.getDate());
  const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  const yesterday = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1);
  if (day.getTime() === today.getTime()) {
    return 'Today';
  }
  if (day.getTime() === yesterday.getTime()) {
    return 'Yesterday';
  }
  const monthDay = `${months[date.getMonth()]} ${date.getDate()}`;
  return date.getFullYear() === now.getFullYear() ? monthDay : `${monthDay} ${date.getFullYear()}`;
}

/** "18:42". */
export function formatClock(date: Date): string {
  return `${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

/** "31 Oct 2026, 18:42". */
export function formatDateTime(date: Date): string {
  return `${date.getDate()} ${months[date.getMonth()]} ${date.getFullYear()}, ${formatClock(date)}`;
}

/** "3 hours ago". */
export function timeAgo(date: Date, now: Date): string {
  const seconds = Math.max(0, Math.floor((now.getTime() - date.getTime()) / 1000));
  const units: [number, string][] = [
    [86400 * 365, 'year'],
    [86400 * 30, 'month'],
    [86400, 'day'],
    [3600, 'hour'],
    [60, 'minute'],
  ];
  for (const [size, name] of units) {
    if (seconds >= size) {
      const n = Math.floor(seconds / size);
      return `${n} ${name}${n === 1 ? '' : 's'} ago`;
    }
  }
  return 'just now';
}

/** "31 Oct 18:42". */
export function formatTime(date: Date): string {
  return `${formatDay(date)} ${formatClock(date)}`;
}
