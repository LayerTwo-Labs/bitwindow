import type { GetNetworkInfoResponse, Peer } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import type { GetNetworkStatsResponse } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import type {
  BinaryStatusMsg,
  GetCoreMempoolInfoResponse,
  GetMainchainBlockchainInfoResponse,
} from '@/gen/orchestrator/v1/orchestrator_pb';
import { compactDuration, durationSeconds, formatBytes, peerDetails } from '@/lib/network';

/** A local time as Dart DateTime.toString prints it: 2026-12-28 09:15:49.000. */
export function dartTime(d: Date): string {
  const p = (n: number, w = 2) => String(n).padStart(w, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())} ${p(d.getHours())}:${p(d.getMinutes())}:${p(d.getSeconds())}.${p(d.getMilliseconds(), 3)}`;
}

/** A title, and its values by label. */
export type DebugSection = { title: string; rows: [string, string][] };

/** What the node says about itself, its chain and its mempool. */
export type NodeInfo = {
  chain: GetMainchainBlockchainInfoResponse;
  network: GetNetworkInfoResponse;
  mempool: GetCoreMempoolInfoResponse;
};

/** The sections of the Information tab. datadir is the data directory of Core, or "" for the default. */
export function nodeSections({ chain, network, mempool }: NodeInfo, datadir: string, symbol: string): DebugSection[] {
  return [
    {
      title: 'General Info',
      rows: [
        ['Client Version', `${network.version}`],
        ['User Agent', network.subversion],
        ['Protocol Version', `${network.protocolVersion}`],
        ['Datadir', datadir || 'default'],
      ],
    },
    {
      title: 'Network Info',
      rows: [
        ['Chain', chain.chain],
        ['Network Activity', network.networkActive ? 'Enabled' : 'Disabled'],
      ],
    },
    {
      title: 'Blockchain Info',
      rows: [
        ['Current Number of Blocks', `${chain.blocks}`],
        ['Headers', `${chain.headers}`],
        ['Verification Progress', `${(chain.verificationProgress * 100).toFixed(0)}%`],
        ['Difficulty', `${chain.difficulty}`],
        ['Size on Disk', `${chain.sizeOnDisk} bytes`],
        ['Last Block Time', chain.time > 0n ? dartTime(new Date(Number(chain.time) * 1000)) : 'Loading...'],
      ],
    },
    {
      title: 'Mempool Info',
      rows: [
        ['Transaction Count', `${mempool.size}`],
        ['Memory Usage', `${mempool.usage} bytes`],
        ['Total Fee', `${mempool.totalFee} ${symbol}`],
        ['Min Relay Fee', `${mempool.minRelayTxFee} ${symbol}`],
      ],
    },
  ];
}

/** The sections of the Network tab. */
export function networkSections(stats: GetNetworkStatsResponse): DebugSection[] {
  return [
    {
      title: 'Connection Status',
      rows: [
        ['Connected Peers', `${stats.peerCount}`],
        ['Inbound Connections', `${stats.connectionsIn}`],
        ['Outbound Connections', `${stats.connectionsOut}`],
      ],
    },
    {
      title: 'Block Information',
      rows: [
        ['Current Height', `${stats.blockHeight}`],
        ['Average Block Time', compactDuration(stats.avgBlockTime)],
        ['Difficulty', stats.difficulty.toFixed(2)],
      ],
    },
    {
      title: 'Network Activity',
      rows: [
        ['Total Bytes Received', `${stats.totalBytesReceived} bytes`],
        ['Total Bytes Sent', `${stats.totalBytesSent} bytes`],
        ['Network Version', `${stats.networkVersion}`],
      ],
    },
    ...(stats.bitcoindBandwidth
      ? [
          {
            title: `Bitcoind Process (PID ${stats.bitcoindBandwidth.pid})`,
            rows: [['Connections', `${stats.bitcoindBandwidth.connectionCount}`]] as [string, string][],
          },
        ]
      : []),
    ...(stats.enforcerBandwidth
      ? [
          {
            title: `Enforcer Process (PID ${stats.enforcerBandwidth.pid})`,
            rows: [['Connections', `${stats.enforcerBandwidth.connectionCount}`]] as [string, string][],
          },
        ]
      : []),
  ];
}

/** The ping of a peer, such as "42 ms". */
export function pingText(peer: Peer): string {
  return `${Math.round(durationSeconds(peer.pingTime) * 1000)} ms`;
}

export function directionText(peer: Peer): string {
  return peer.inbound ? 'Inbound' : 'Outbound';
}

/** The second line of a peer row: its version and its direction. */
export function peerSubtitle(peer: Peer): string {
  return [peer.subver, directionText(peer)].filter((part) => part !== '').join(' · ');
}

/** The values at the top of the panel of a peer. */
export function peerTop(peer: Peer): [string, string][] {
  return [
    ['Address', peer.addr],
    ['Subversion', peer.subver],
    ['Connection', directionText(peer)],
    ['Ping', pingText(peer)],
    ['Received', formatBytes(Number(peer.bytesReceived))],
    ['Sent', formatBytes(Number(peer.bytesSent))],
  ];
}

const topFields = new Set(['ID', 'Address', 'Subversion', 'Inbound', 'Ping Time', 'Bytes Sent', 'Bytes Received']);

/** The other fields of a peer, in groups, with no empty value and none of the top values. */
export function peerGroups(peer: Peer): DebugSection[] {
  return peerDetails(peer).map((group) => ({
    title: group.title,
    rows: group.rows.filter(([label, value]) => value !== '' && !topFields.has(label)),
  }));
}

/** The download state of a binary. */
export function downloadText(binary: BinaryStatusMsg): string {
  return binary.downloaded ? 'Downloaded' : 'Not downloaded';
}

/** The second line of a binary row: its version and its download state. */
export function binarySubtitle(binary: BinaryStatusMsg): string {
  return [binary.version, downloadText(binary)].filter((part) => part !== '').join(' · ');
}

/** The error of a read of a page, such as "Could not read the peers. Core is down." */
export function readFailure(failure: string, reason: string): string {
  return `${failure}. ${reason}${/[.!?]$/.test(reason) ? '' : '.'}`;
}
