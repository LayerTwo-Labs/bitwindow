import { create } from '@bufbuild/protobuf';
import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { NodeActionPanel, NodeSettingsPanel } from '@/components/sidechain-node';
import { nodeMenu } from '@/components/sidechains';
import { BinaryStatusMsgSchema, BinaryType, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { RpcProvider } from '@/lib/rpc';
import type { DownloadProgress } from '@/lib/sidechains';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/sidechains',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

const binary = (fields: Parameters<typeof create<typeof BinaryStatusMsgSchema>>[1]) =>
  create(BinaryStatusMsgSchema, { name: 'thunder', displayName: 'Thunder', chainLayer: 2, slot: 9, port: 6009, ...fields });

type Call = { method: string; name: string; force?: boolean; forceBackend?: boolean };

function orchestrator(calls: Call[]) {
  const record = (method: string) => (req: { name: string; force?: boolean; forceBackend?: boolean }) => {
    calls.push({
      method,
      name: req.name,
      ...(req.force ? { force: true } : {}),
      ...(req.forceBackend ? { forceBackend: true } : {}),
    });
    return {};
  };
  return createRouterTransport(({ service }) => {
    service(OrchestratorService, {
      startBinary: record('start'),
      stopBinary: record('stop'),
      downloadBinary: record('download'),
      getBinaryVersion: () => ({ version: '0.14.2', binaryPath: '/data/assets/bin/thunder' }),
    });
  });
}

const labels = (items: { label: string }[]) => items.map((i) => i.label);

describe('nodeMenu', () => {
  const run = vi.fn();
  const open = vi.fn();

  it('offers a download for a chain that is not on disk', () => {
    expect(labels(nodeMenu(binary({ downloadable: true }), false, run, open))).toEqual(['Download Thunder']);
    expect(labels(nodeMenu(binary({}), false, run, open))).toEqual(['Open Thunder']);
  });

  it('offers stop and update for a running node', () => {
    expect(labels(nodeMenu(binary({ downloaded: true, connected: true, updateAvailable: true }), false, run, open))).toEqual([
      'Open Thunder',
      'Stop Thunder',
      'Update Thunder',
    ]);
  });

  it('offers only open while a download runs', () => {
    expect(labels(nodeMenu(binary({ downloaded: true, updateAvailable: true }), true, run, open))).toEqual(['Open Thunder']);
  });

  it('runs the action with its kind', () => {
    const items = nodeMenu(binary({ downloaded: true }), false, run, open);
    items[1].onSelect();
    expect(run).toHaveBeenCalledWith(expect.objectContaining({ name: 'thunder' }), 'start');
  });
});

describe('NodeActionPanel', () => {
  it('warns before a download of a chain that Layer Two Labs did not make', async () => {
    const calls: Call[] = [];
    const onClose = vi.fn();
    render(
      <RpcProvider transport={orchestrator(calls)}>
        <NodeActionPanel binary={binary({ name: 'sidepot', displayName: 'Sidepot' })} kind="download" downloads={new Map()} onClose={onClose} />
      </RpcProvider>,
    );
    expect(screen.getByRole('region', { name: 'Download Sidepot?' })).toBeTruthy();
    expect(screen.getByText(/has not been audited for security issues/)).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Download Anyway' }));
    await waitFor(() => expect(onClose).toHaveBeenCalled());
    expect(calls).toEqual([{ method: 'download', name: 'sidepot' }]);
  });

  it('starts the bare node of a sidechain, not its app window', async () => {
    const calls: Call[] = [];
    render(
      <RpcProvider transport={orchestrator(calls)}>
        <NodeActionPanel binary={binary({ downloaded: true })} kind="start" downloads={new Map()} onClose={() => {}} />
      </RpcProvider>,
    );
    fireEvent.click(screen.getByRole('button', { name: 'Start' }));
    await waitFor(() => expect(calls).toEqual([{ method: 'start', name: 'thunder', forceBackend: true }]));
  });

  it('downloads a Layer Two Labs chain with no warning', () => {
    render(
      <RpcProvider transport={orchestrator([])}>
        <NodeActionPanel binary={binary({ downloadable: true })} kind="download" downloads={new Map()} onClose={() => {}} />
      </RpcProvider>,
    );
    expect(screen.getByRole('region', { name: 'Download Thunder' })).toBeTruthy();
    expect(screen.queryByText(/has not been audited/)).toBeNull();
    expect(screen.getByRole('button', { name: 'Download' })).toBeTruthy();
  });

  it('stops a running node, updates it and starts it again', async () => {
    const calls: Call[] = [];
    const onClose = vi.fn();
    const running = binary({ downloaded: true, connected: true, updateAvailable: true, downloadedTimestampUnix: 100n });
    const view = (downloads: Map<number, DownloadProgress>, node = running) => (
      <RpcProvider transport={orchestrator(calls)}>
        <NodeActionPanel binary={node} kind="update" downloads={downloads} onClose={onClose} />
      </RpcProvider>
    );
    const { rerender } = render(view(new Map()));
    fireEvent.click(screen.getByRole('button', { name: 'Update' }));
    await waitFor(() => expect(calls.map((c) => c.method)).toEqual(['stop', 'download']));
    expect(calls[1]).toMatchObject({ force: true });

    const installed = binary({ ...running, downloadedTimestampUnix: 200n });
    rerender(view(new Map([[BinaryType.THUNDER, { mbDownloaded: 4, mbTotal: 8 }]]), installed));
    expect(await screen.findByText('50%')).toBeTruthy();
    expect(onClose).not.toHaveBeenCalled();
    expect(calls.map((c) => c.method)).toEqual(['stop', 'download']);

    rerender(view(new Map()));
    await waitFor(() => expect(onClose).toHaveBeenCalled());
    expect(calls.map((c) => c.method)).toEqual(['stop', 'download', 'start']);
    expect(calls[2]).toMatchObject({ forceBackend: true });
  });

  it('restarts a node that starts up, after a download that shows no progress', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    try {
      const calls: Call[] = [];
      const onClose = vi.fn();
      render(
        <RpcProvider transport={orchestrator(calls)}>
          <NodeActionPanel
            binary={binary({ downloaded: true, running: true, initializing: true, updateAvailable: true })}
            kind="update"
            downloads={new Map()}
            onClose={onClose}
          />
        </RpcProvider>,
      );
      fireEvent.click(screen.getByRole('button', { name: 'Update' }));
      await waitFor(() => expect(calls.map((c) => c.method)).toEqual(['stop', 'download']));
      expect(onClose).not.toHaveBeenCalled();
      await vi.advanceTimersByTimeAsync(15 * 60 * 1000);
      await waitFor(() => expect(onClose).toHaveBeenCalled());
      expect(calls.map((c) => c.method)).toEqual(['stop', 'download', 'start']);
    } finally {
      vi.useRealTimers();
    }
  });
});

describe('NodeSettingsPanel', () => {
  it('shows the version, the dates, the hash and the paths', async () => {
    const onUpdate = vi.fn();
    render(
      <RpcProvider transport={orchestrator([])}>
        <NodeSettingsPanel
          binary={binary({
            downloaded: true,
            updateAvailable: true,
            repoUrl: 'https://github.com/LayerTwo-Labs/thunder-rust',
            sha256: 'a'.repeat(32) + 'b'.repeat(32),
          })}
          progress={undefined}
          onUpdate={onUpdate}
          onClose={() => {}}
        />
      </RpcProvider>,
    );
    expect(screen.getByRole('region', { name: 'Thunder' })).toBeTruthy();
    expect(screen.getByText('Layer 2 · 127.0.0.1:6009')).toBeTruthy();
    expect(await screen.findByText('0.14.2')).toBeTruthy();
    expect(screen.getByText('https://github.com/LayerTwo-Labs/thunder-rust')).toBeTruthy();
    expect(screen.getAllByText('N/A')).toHaveLength(2);
    expect(screen.getByRole('heading', { name: 'Hash Verification' })).toBeTruthy();
    expect(screen.getByText('a'.repeat(32) + 'b'.repeat(32))).toBeTruthy();
    expect(screen.getByText('Not compared — one of the two hashes is missing.')).toBeTruthy();
    expect(screen.getByRole('heading', { name: 'Paths' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Copy Binary Asset Path' })).toBeTruthy();
    expect(screen.getByText('/data/assets/bin/thunder')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Update' }));
    expect(onUpdate).toHaveBeenCalled();
  });

  it('asks for a download when the node has no hash', () => {
    render(
      <RpcProvider transport={orchestrator([])}>
        <NodeSettingsPanel binary={binary({ version: 'latest' })} progress={undefined} onUpdate={() => {}} onClose={() => {}} />
      </RpcProvider>,
    );
    expect(screen.getByText('No hash data available (re-download to verify)')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Update' })).toBeNull();
  });

  it('shows the update while it downloads', () => {
    render(
      <RpcProvider transport={orchestrator([])}>
        <NodeSettingsPanel
          binary={binary({ version: 'latest' })}
          progress={{ mbDownloaded: 1, mbTotal: 4 }}
          onUpdate={() => {}}
          onClose={() => {}}
        />
      </RpcProvider>,
    );
    expect(screen.getByText('Updating')).toBeTruthy();
  });
});
