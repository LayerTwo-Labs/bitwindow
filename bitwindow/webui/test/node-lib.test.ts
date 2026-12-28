import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { BinaryStatusMsgSchema, ChainSyncSchema } from '@/gen/orchestrator/v1/orchestrator_pb';
import { blockProgress, daemonLine, daemonMessage, daemonOf, daemonStatus } from '@/lib/node';

const sync = (blocks: number, headers: number) => create(ChainSyncSchema, { blocks, headers });
const daemon = (fields: Parameters<typeof create<typeof BinaryStatusMsgSchema>>[1]) =>
  daemonOf(create(BinaryStatusMsgSchema, { name: 'bitcoind', ...fields }));

describe('node lines', () => {
  it('says the block of a sync', () => {
    expect(blockProgress(sync(902118, 902118))).toBe('Block 902 118');
    expect(blockProgress(sync(12, 20))).toBe('Block 12 of 20');
  });

  it('says the state of a program in one line', () => {
    expect(daemonLine(daemon({ connected: true }), sync(902118, 902118))).toBe('Synced · block 902 118');
    expect(daemonLine(daemon({ connected: true }), sync(12, 20))).toBe('Block 12 of 20');
    expect(daemonLine(daemon({ connected: true }), undefined)).toBe('Connected');
    expect(daemonLine(daemon({ initializing: true }), undefined)).toBe('Starting');
    expect(daemonLine(daemon({}), undefined)).toBe('Not running');
    expect(daemonLine(daemon({ startupError: 'bad conf' }), undefined)).toBe('bad conf');
    expect(daemonLine(daemon({ connected: true, connectionError: 'no zmq' }), undefined)).toBe('no zmq');
    expect(daemonLine(daemonOf(undefined), undefined)).toBe('Not running');
  });

  it('gives the status icon, word and details of a program', () => {
    expect(daemonStatus(daemon({ connected: true }), sync(5, 5))).toEqual({
      icon: 'circleCheck',
      state: 'Synced',
      details: ['Block 5'],
    });
    expect(daemonStatus(daemon({ connected: true }), sync(5, 9), { remote: true })).toEqual({
      icon: 'clock',
      state: 'Syncing',
      details: ['Remote', 'Block 5 of 9'],
    });
    expect(daemonStatus(daemon({ connectionError: 'down' }), undefined).state).toBe('Not connected');
    expect(daemonStatus(daemon({ stopping: true }), undefined).state).toBe('Stopping');
    expect(daemonStatus(daemon({}), undefined, { downloading: true }).state).toBe('Downloading');
    expect(daemonStatus(daemon({}), undefined)).toEqual({ icon: 'circle', state: 'Not running', details: [] });
    expect(daemonMessage(daemon({ startupError: ' bad conf ' }))).toBe('bad conf');
  });
});
