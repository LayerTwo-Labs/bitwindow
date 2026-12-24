import type { Duration, Timestamp } from '@bufbuild/protobuf/wkt';
import {
  type Peer,
  Peer_ConnectionType,
  Peer_Network,
  Peer_TransportProtocol,
} from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import type { BinaryStatusMsg } from '@/gen/orchestrator/v1/orchestrator_pb';
import type { Tone } from '@/lib/l1';

export const sampleMs = 5000;
export const maxSamples = 60;
export const statsLightModeError = 'Network stats need full mode, which runs a local Bitcoin node';
export const peersLightModeError = 'The peer list needs full mode, which runs a local Bitcoin node';

export type BandwidthSample = { time: number; totalRx: number; totalTx: number; rxRate: number; txRate: number };

function sample(
  time: number,
  totalRx: number,
  totalTx: number,
  previous: BandwidthSample | undefined,
): BandwidthSample {
  const seconds = previous ? (time - previous.time) / 1000 : 0;
  const rate = (total: number, before: number) => (seconds > 0 ? Math.max(0, (total - before) / seconds) : 0);
  return {
    time,
    totalRx,
    totalTx,
    rxRate: previous ? rate(totalRx, previous.totalRx) : 0,
    txRate: previous ? rate(totalTx, previous.totalTx) : 0,
  };
}

/** [history] with a sample of the byte totals at [time]. After a pause of the poll, it first adds one sample for each missed interval, at the mean rate of the pause. */
export function addSample(
  history: BandwidthSample[],
  time: number,
  totalRx: number,
  totalTx: number,
): BandwidthSample[] {
  const next = [...history];
  const previous = next.at(-1);
  if (previous) {
    const span = time - previous.time;
    const missed = Math.min(Math.round(span / sampleMs) - 1, maxSamples);
    for (let i = missed; i >= 1; i--) {
      const at = time - sampleMs * i;
      const f = (at - previous.time) / span;
      next.push(
        sample(
          at,
          previous.totalRx + (totalRx - previous.totalRx) * f,
          previous.totalTx + (totalTx - previous.totalTx) * f,
          next.at(-1),
        ),
      );
    }
  }
  next.push(sample(time, totalRx, totalTx, next.at(-1)));
  return next.slice(-maxSamples);
}

/** The top of the bandwidth graph: the peak rate plus 10%, at least 1 KB/s. */
export function graphMaxY(history: BandwidthSample[]): number {
  return history.reduce((max, s) => Math.max(max, s.rxRate, s.txRate), 1024) * 1.1;
}

const unitSteps = ['KB', 'MB', 'GB'];

/** "512 B", "1.50 KB", "3.20 GB". */
export function formatBytes(bytes: number, digits = 2): string {
  if (bytes < 1024) {
    return `${bytes} B`;
  }
  let value = bytes / 1024;
  let unit = 0;
  while (value >= 1024 && unit < unitSteps.length - 1) {
    value /= 1024;
    unit++;
  }
  return `${value.toFixed(unit === unitSteps.length - 1 ? 2 : digits)} ${unitSteps[unit]}`;
}

/** "12 B/s", "1.5 KB/s", "2.0 MB/s". */
export function formatBandwidth(bytesPerSec: number, smallDigits = 0): string {
  if (bytesPerSec < 1024) {
    return `${bytesPerSec.toFixed(smallDigits)} B/s`;
  }
  if (bytesPerSec < 1024 * 1024) {
    return `${(bytesPerSec / 1024).toFixed(1)} KB/s`;
  }
  return `${(bytesPerSec / (1024 * 1024)).toFixed(1)} MB/s`;
}

const hashUnits: [number, string][] = [
  [1e12, 'TH/s'],
  [1e9, 'GH/s'],
  [1e6, 'MH/s'],
  [1e3, 'KH/s'],
];

export function formatHashrate(hashrate: number): string {
  for (const [size, unit] of hashUnits) {
    if (hashrate >= size) {
      return `${(hashrate / size).toFixed(2)} ${unit}`;
    }
  }
  return `${hashrate.toFixed(0)} H/s`;
}

const durationUnits: [string, number][] = [
  ['y', 365 * 86400],
  ['w', 7 * 86400],
  ['d', 86400],
  ['h', 3600],
  ['m', 60],
  ['s', 1],
];

/** A duration in its two largest units, such as "45s", "14m14s", "3h05m" or "5w". */
export function compactDuration(totalSeconds: number): string {
  const seconds = Math.floor(totalSeconds);
  if (seconds <= 0) {
    return '0s';
  }
  const i = durationUnits.findIndex(([, size]) => seconds >= size);
  const [name, size] = durationUnits[i];
  const head = `${Math.floor(seconds / size)}${name}`;
  const next = durationUnits[i + 1];
  if (!next) {
    return head;
  }
  const [subName, subSize] = next;
  const sub = Math.floor((seconds % size) / subSize);
  if (sub === 0) {
    return head;
  }
  const width = `${size / subSize - 1}`.length;
  return `${head}${`${sub}`.padStart(width, '0')}${subName}`;
}

export function durationMicros(d: Duration | undefined): number {
  return d ? Number(d.seconds) * 1_000_000 + Math.floor(d.nanos / 1000) : 0;
}

export function durationSeconds(d: Duration | undefined): number {
  return d ? Number(d.seconds) + d.nanos / 1e9 : 0;
}

export function timestampSeconds(t: Timestamp | undefined): number {
  return t ? Number(t.seconds) : 0;
}

/** "-", "850 µs", "12 ms", "1.20 s". */
export function formatPing(micros: number): string {
  if (micros <= 0) {
    return '-';
  }
  if (micros < 1000) {
    return `${micros} µs`;
  }
  if (micros < 1_000_000) {
    return `${(micros / 1000).toFixed(0)} ms`;
  }
  return `${(micros / 1_000_000).toFixed(2)} s`;
}

function enumName(name: string | undefined): string {
  return (name ?? 'unspecified').toLowerCase();
}

export function peerNetwork(p: Peer): string {
  return enumName(Peer_Network[p.network]);
}

export function peerConnectionType(p: Peer): string {
  return enumName(Peer_ConnectionType[p.connectionType]);
}

export function peerTransport(p: Peer): string {
  return enumName(Peer_TransportProtocol[p.transportProtocol]);
}

/** The time since the peer connected, at [now] in ms. */
export function peerConnectedFor(p: Peer, now: number): string {
  return p.connectedAt ? compactDuration(now / 1000 - Number(p.connectedAt.seconds)) : '-';
}

export type PeerSortKey = 'addr' | 'direction' | 'ping' | 'sent' | 'recv' | 'conntime';

export function peerSortValue(p: Peer, key: PeerSortKey): string | number {
  switch (key) {
    case 'direction':
      return p.inbound ? 0 : 1;
    case 'ping':
      return durationMicros(p.pingTime);
    case 'sent':
      return Number(p.bytesSent);
    case 'recv':
      return Number(p.bytesReceived);
    case 'conntime':
      return timestampSeconds(p.connectedAt);
    default:
      return p.addr;
  }
}

function dateText(seconds: number): string {
  return seconds === 0 ? 'Never' : new Date(seconds * 1000).toLocaleString();
}

/** Every field of a peer, in the groups of the Peer Details panel. */
export function peerDetails(p: Peer): { title: string; rows: [string, string][] }[] {
  return [
    {
      title: 'Connection',
      rows: [
        ['ID', `${p.id}`],
        ['Address', p.addr],
        ['Bind Address', p.addrBind],
        ['Local Address', p.addrLocal],
        ['Network', peerNetwork(p)],
        ['Connection Type', peerConnectionType(p)],
        ['Transport Protocol', peerTransport(p)],
        ['Session ID', p.sessionId],
      ],
    },
    {
      title: 'Status',
      rows: [
        ['Version', `${p.version}`],
        ['Subversion', p.subver],
        ['Services', p.services],
        ['Service Names', p.servicesNames.join(', ')],
        ['Inbound', `${p.inbound}`],
        ['Relay Transactions', `${p.relayTransactions}`],
        ['Time Offset', `${p.timeOffset ? Number(p.timeOffset.seconds) : 0}s`],
        ['Ping Time', `${durationSeconds(p.pingTime)}s`],
        ['Min Ping', `${durationSeconds(p.minPing)}s`],
      ],
    },
    {
      title: 'Sync Status',
      rows: [
        ['Starting Height', `${p.startingHeight}`],
        ['Synced Headers', `${p.syncedHeaders}`],
        ['Synced Blocks', `${p.syncedBlocks}`],
        ['Last Transaction', dateText(timestampSeconds(p.lastTransactionAt))],
        ['Last Block', dateText(timestampSeconds(p.lastBlockAt))],
      ],
    },
    {
      title: 'Traffic',
      rows: [
        ['Bytes Sent', `${p.bytesSent} bytes`],
        ['Bytes Received', `${p.bytesReceived} bytes`],
        ['Last Send', dateText(timestampSeconds(p.lastSendAt))],
        ['Last Receive', dateText(timestampSeconds(p.lastRecvAt))],
      ],
    },
  ];
}

export function processStatus(b: BinaryStatusMsg): { label: string; tone: Tone } {
  if (b.connected) {
    return { label: 'Connected', tone: 'success' };
  }
  if (b.initializing) {
    return { label: 'Initializing', tone: 'warning' };
  }
  return { label: 'Disconnected', tone: 'error' };
}

export function peerCountText(count: number): string {
  return `${count} peer${count === 1 ? '' : 's'}`;
}
