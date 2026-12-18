import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { Peer_ConnectionType, Peer_Network, PeerSchema } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import { BinaryStatusMsgSchema } from '@/gen/orchestrator/v1/orchestrator_pb';
import {
  addSample,
  compactDuration,
  formatBandwidth,
  formatBytes,
  formatHashrate,
  formatPing,
  graphMaxY,
  maxSamples,
  peerConnectedFor,
  peerCountText,
  peerDetails,
  peerSortValue,
  processStatus,
  sampleMs,
} from '@/lib/network';

describe('addSample', () => {
  it('gives the rate since the last sample', () => {
    let h = addSample([], 0, 1000, 500);
    expect(h[0].rxRate).toBe(0);
    h = addSample(h, sampleMs, 6000, 1500);
    expect(h).toHaveLength(2);
    expect(h[1].rxRate).toBe(1000);
    expect(h[1].txRate).toBe(200);
  });

  it('fills a pause with one sample per interval at the mean rate', () => {
    let h = addSample([], 0, 0, 0);
    h = addSample(h, sampleMs * 4, 4000, 0);
    expect(h.map((s) => s.time)).toEqual([0, 5000, 10000, 15000, 20000]);
    expect(h.slice(1).map((s) => s.rxRate)).toEqual([200, 200, 200, 200]);
  });

  it('keeps the last 60 samples and gives no negative rate after a counter reset', () => {
    let h = addSample([], 0, 0, 0);
    for (let i = 1; i <= 100; i++) {
      h = addSample(h, i * sampleMs, i * 10, 0);
    }
    expect(h).toHaveLength(maxSamples);
    h = addSample(h, 101 * sampleMs, 0, 0);
    expect(h.at(-1)?.rxRate).toBe(0);
  });
});

describe('formats', () => {
  it('formats bytes, rates and hashrates as the app does', () => {
    expect(formatBytes(512)).toBe('512 B');
    expect(formatBytes(1536)).toBe('1.50 KB');
    expect(formatBytes(1536, 1)).toBe('1.5 KB');
    expect(formatBytes(3 * 1024 ** 3)).toBe('3.00 GB');
    expect(formatBandwidth(12.4)).toBe('12 B/s');
    expect(formatBandwidth(2048)).toBe('2.0 KB/s');
    expect(formatBandwidth(3 * 1024 * 1024)).toBe('3.0 MB/s');
    expect(formatHashrate(500)).toBe('500 H/s');
    expect(formatHashrate(2.5e9)).toBe('2.50 GH/s');
    expect(formatPing(0)).toBe('-');
    expect(formatPing(850)).toBe('850 µs');
    expect(formatPing(12_000)).toBe('12 ms');
    expect(formatPing(1_200_000)).toBe('1.20 s');
    expect(peerCountText(1)).toBe('1 peer');
    expect(peerCountText(3)).toBe('3 peers');
  });

  it('gives a duration in its two largest units', () => {
    expect(compactDuration(0)).toBe('0s');
    expect(compactDuration(45)).toBe('45s');
    expect(compactDuration(854)).toBe('14m14s');
    expect(compactDuration(3 * 3600 + 300)).toBe('3h05m');
    expect(compactDuration(35 * 86400)).toBe('5w');
  });

  it('puts the top of the graph 10% over the peak, at least 1 KB/s', () => {
    expect(graphMaxY([])).toBeCloseTo(1126.4);
    expect(graphMaxY(addSample(addSample([], 0, 0, 0), sampleMs, 50_000, 0))).toBeCloseTo(11_000);
  });
});

describe('peers', () => {
  const peer = create(PeerSchema, {
    id: 4,
    addr: '127.0.0.1:18444',
    network: Peer_Network.IPV4,
    connectionType: Peer_ConnectionType.OUTBOUND_FULL_RELAY,
    inbound: true,
    bytesSent: 10n,
    bytesReceived: 20n,
    pingTime: { seconds: 0n, nanos: 2_500_000 },
    connectedAt: { seconds: 1000n, nanos: 0 },
  });

  it('sorts by each column', () => {
    expect(peerSortValue(peer, 'addr')).toBe('127.0.0.1:18444');
    expect(peerSortValue(peer, 'direction')).toBe(0);
    expect(peerSortValue(peer, 'ping')).toBe(2500);
    expect(peerSortValue(peer, 'recv')).toBe(20);
    expect(peerSortValue(peer, 'conntime')).toBe(1000);
  });

  it('lists every group of the peer details', () => {
    const groups = peerDetails(peer);
    expect(groups.map((g) => g.title)).toEqual(['Connection', 'Status', 'Sync Status', 'Traffic']);
    const rows = new Map(groups.flatMap((g) => g.rows));
    expect(rows.get('Network')).toBe('ipv4');
    expect(rows.get('Connection Type')).toBe('outbound_full_relay');
    expect(rows.get('Ping Time')).toBe('0.0025s');
    expect(rows.get('Last Block')).toBe('Never');
    expect(peerConnectedFor(peer, 1_090_000)).toBe('1m30s');
  });

  it('gives the process status of a binary', () => {
    expect(processStatus(create(BinaryStatusMsgSchema, { connected: true })).label).toBe('Connected');
    expect(processStatus(create(BinaryStatusMsgSchema, { initializing: true })).tone).toBe('warning');
    expect(processStatus(create(BinaryStatusMsgSchema, {})).label).toBe('Disconnected');
  });
});
