import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { type ReactNode, useState } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { ConsolePage } from '@/components/console';
import { LogsPage } from '@/components/logs';
import { BinaryStatusMsgSchema, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';
import { storeSession } from '@/lib/token';

const replace = vi.fn();
let search = new URLSearchParams();
vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace }),
  usePathname: () => '/console',
  useSearchParams: () => search,
}));

const binaries = [
  create(BinaryStatusMsgSchema, { name: 'bitcoind', displayName: 'Bitcoin Core', chainLayer: 1, running: true }),
  create(BinaryStatusMsgSchema, { name: 'enforcer', displayName: 'Enforcer', chainLayer: 1, running: true }),
  create(BinaryStatusMsgSchema, {
    name: 'thunder',
    displayName: 'Thunder',
    chainLayer: 2,
    slot: 9,
    downloaded: true,
    running: true,
  }),
];

function Seed({ children }: { children: ReactNode }) {
  const queryClient = useQueryClient();
  useState(() => queryClient.setQueryData(keys.binaries, binaries));
  return children;
}

type Calls = {
  core: { method: string; params: string; wallet: string }[];
  thunder: { method: string; params: string }[];
};

function drivechaind(calls: Calls, logs: Partial<Record<string, unknown>> = {}) {
  return createRouterTransport(({ service }) => {
    service(WalletManagerService, { getWalletStatus: () => ({ state: WalletState.UNLOCKED, encrypted: true }) });
    service(OrchestratorService, {
      coreRawCall: (req) => {
        calls.core.push({ method: req.method, params: req.paramsJson, wallet: req.wallet });
        switch (req.method) {
          case 'help':
            return { resultJson: JSON.stringify('== Blockchain ==\ngetblockchaininfo\ngetblockcount\n== Wallet ==\ngetnewaddress') };
          case 'getblockchaininfo':
            return { resultJson: '{"chain":"regtest","blocks":120,"fee":0.00001000}' };
          case 'getnewaddress':
            return { resultJson: '"bcrt1qnew"' };
          default:
            throw new ConnectError('Method not found', Code.Internal);
        }
      },
      ...logs,
    });
    service(ThunderService, {
      callRaw: (req) => {
        calls.thunder.push({ method: req.method, params: req.paramsJson });
        if (req.method === 'openapi_schema') {
          return { resultJson: '{"paths":{"balance":{},"get_block":{}}}' };
        }
        return { resultJson: '{"total_sats":5}' };
      },
    });
  });
}

function renderWith(ui: ReactNode, calls: Calls, logs?: Partial<Record<string, unknown>>) {
  render(
    <RpcProvider transport={drivechaind(calls, logs)} bitwindowdTransport={createRouterTransport(() => {})}>
      <Seed>{ui}</Seed>
    </RpcProvider>,
  );
}

const newCalls = (): Calls => ({ core: [], thunder: [] });

async function run(line: string) {
  const field = screen.getByRole('textbox', { name: 'Command' });
  fireEvent.change(field, { target: { value: line } });
  fireEvent.keyDown(field, { key: 'Enter' });
}

const output = () => screen.getByRole('log', { name: 'Console output' });

beforeEach(() => {
  storeSession({ drivechaind: 'tok', bitwindowd: 'tok2', bitwindowdUrl: 'http://localhost:30301' });
});

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
  replace.mockReset();
  search = new URLSearchParams();
});

describe('ConsolePage', () => {
  it('runs a Core command and shows the error of a bad one', async () => {
    const calls = newCalls();
    renderWith(<ConsolePage />, calls);
    await run('getblockchaininfo');
    expect(
      await within(output()).findByText('{ "chain": "regtest", "blocks": 120, "fee": 0.00001000 }', {
        normalizer: (t) => t.replace(/\s+/g, ' ').trim(),
      }),
    ).toBeTruthy();
    expect(calls.core.find((c) => c.method === 'getblockchaininfo')).toEqual({
      method: 'getblockchaininfo',
      params: '',
      wallet: '',
    });

    await run('-rpcwallet=miner getnewaddress "" bech32');
    expect(await within(output()).findByText('bcrt1qnew')).toBeTruthy();
    expect(calls.core.at(-1)).toEqual({ method: 'getnewaddress', params: '["","bech32"]', wallet: 'miner' });

    await run('notacommand');
    expect(await within(output()).findByText('Error: Method not found')).toBeTruthy();
    expect(within(output()).getAllByText('getblockchaininfo')).toHaveLength(1);
  });

  it('walks the history with the arrow keys and completes with tab', async () => {
    const calls = newCalls();
    renderWith(<ConsolePage />, calls);
    await run('getblockchaininfo');
    await within(output()).findByText(/regtest/);
    await waitFor(() => expect(calls.core.some((c) => c.method === 'help')).toBe(true));
    await waitFor(() => expect(calls.thunder.some((c) => c.method === 'openapi_schema')).toBe(true));
    await run('getnewaddress');
    await within(output()).findByText('bcrt1qnew');

    const field = screen.getByRole('textbox', { name: 'Command' }) as HTMLInputElement;
    fireEvent.keyDown(field, { key: 'ArrowUp' });
    expect(field.value).toBe('getnewaddress');
    fireEvent.keyDown(field, { key: 'ArrowUp' });
    expect(field.value).toBe('getblockchaininfo');
    fireEvent.keyDown(field, { key: 'ArrowDown' });
    fireEvent.keyDown(field, { key: 'ArrowDown' });
    expect(field.value).toBe('');

    fireEvent.change(field, { target: { value: 'getblockc' } });
    const list = await screen.findByRole('listbox', { name: 'Command suggestions' });
    expect(within(list).getAllByRole('option').map((o) => o.textContent)).toEqual([
      'getblockchaininfobitcoin-clitab',
      'getblockcountbitcoin-cli',
    ]);
    fireEvent.keyDown(field, { key: 'Tab' });
    expect(field.value).toBe('getblockchaininfo ');

    fireEvent.change(field, { target: { value: 'bal' } });
    fireEvent.click(within(await screen.findByRole('listbox')).getByRole('option', { name: /balance/ }));
    expect(field.value).toBe('balance ');
    expect(screen.getByText('thunder-cli')).toBeTruthy();
    fireEvent.keyDown(field, { key: 'Enter' });
    expect(await within(output()).findByText(/"total_sats": 5/)).toBeTruthy();
    expect(calls.thunder.at(-1)).toEqual({ method: 'balance', params: '' });
  });

  it('loads the commands again after a failed load', async () => {
    const calls = newCalls();
    let helps = 0;
    renderWith(<ConsolePage />, calls, {
      coreRawCall: (req: { method: string }) => {
        if (req.method === 'help' && helps++ === 0) {
          throw new ConnectError('core is down', Code.Unavailable);
        }
        return { resultJson: req.method === 'help' ? JSON.stringify('getblockchaininfo\ngetblockcount') : '{}' };
      },
    });
    await waitFor(() => expect(helps).toBe(1));
    await run('getblockcount');
    await waitFor(() => expect(helps).toBe(2));
    fireEvent.change(screen.getByRole('textbox', { name: 'Command' }), { target: { value: 'getblockc' } });
    const list = await screen.findByRole('listbox', { name: 'Command suggestions' });
    expect(within(list).getAllByRole('option').map((o) => o.textContent)).toEqual([
      'getblockchaininfobitcoin-clitab',
      'getblockcountbitcoin-cli',
    ]);
  });

  it('posts an enforcer-cli call to the bridge with the token', async () => {
    let posts = 0;
    const fetchMock = vi.spyOn(globalThis, 'fetch').mockImplementation(async (input, init) => {
      const headers = init?.headers as Record<string, string>;
      if (posts++ === 0) {
        return new Response('{"code":"unavailable","message":"enforcer is down"}', { status: 503 });
      }
      expect(String(input)).toBe('/cusf.mainchain.v1.ValidatorService/GetChainTip');
      expect(headers.Authorization).toBe('Bearer tok');
      expect(init?.body).toBe('{}');
      return new Response('{"blockHeaderInfo":{"height":120}}', { status: 200 });
    });
    const calls = newCalls();
    renderWith(<ConsolePage />, calls);
    await screen.findByRole('textbox', { name: 'Command' });
    await run('enforcer-cli cusf.mainchain.v1.ValidatorService/GetChainTip');
    expect(await within(output()).findByText('Error: enforcer is down')).toBeTruthy();
    await run('enforcer-cli cusf.mainchain.v1.ValidatorService/GetChainTip');
    expect(await within(output()).findByText(/"height": 120/)).toBeTruthy();
    await waitFor(() => expect(calls.core.map((c) => c.method)).toEqual(['help']));
    await run('enforcer-cli');
    expect(await within(output()).findByText('usage: enforcer-cli <Service/Method> [json_body]')).toBeTruthy();
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });
});

function fileStream(lines: string[][], calls: { names: string[] }) {
  return async function* (req: { name: string }) {
    calls.names.push(req.name);
    if (req.name === 'enforcer') {
      throw new ConnectError('log file not found', Code.NotFound);
    }
    for (const batch of lines) {
      yield { lines: batch, shrank: false };
    }
    await new Promise(() => {});
  };
}

describe('LogsPage', () => {
  it('streams the file log and the process output', async () => {
    const calls = { names: [] as string[] };
    const processNames: string[] = [];
    renderWith(<LogsPage />, newCalls(), {
      streamLogFile: fileStream([['2026-12-17T10:00:00Z UpdateTip: height=1', '[drivechaind] started']], calls),
      async *streamLogs(req: { name: string }) {
        processNames.push(req.name);
        yield { stream: 'stdout', line: `${req.name} out`, timestampUnix: 1n, runId: 'r', sequence: 1n };
        yield { stream: 'stderr', line: `${req.name} bad`, timestampUnix: 2n, runId: 'r', sequence: 2n };
        await new Promise(() => {});
      },
    });

    const file = await screen.findByRole('log', { name: 'Bitwindow Logs file' });
    await within(file).findByText('started');
    expect(within(file).getAllByRole('listitem').map((row) => row.textContent)).toEqual([
      'starteddrivechaind',
      'UpdateTip: height=12026-12-17T10:00:00Z',
    ]);
    expect(calls.names).toEqual(['bitwindowd']);

    fireEvent.click(screen.getByRole('tab', { name: 'Process Output' }));
    const proc = await screen.findByRole('log', { name: 'Bitwindow Logs process output' });
    expect(await within(proc).findByText('thunder out')).toBeTruthy();
    expect(within(proc).getByText('bitcoind bad')).toBeTruthy();
    expect(within(proc).getAllByText(/ ERR$/)).toHaveLength(3);
    expect(processNames.sort()).toEqual(['bitcoind', 'enforcer', 'thunder']);
  });

  it('shows a missing file and switches the log with the filter menu', async () => {
    search = new URLSearchParams({ name: 'enforcer' });
    const calls = { names: [] as string[] };
    renderWith(<LogsPage />, newCalls(), { streamLogFile: fileStream([], calls) });
    expect(await screen.findByText('Log file not found.')).toBeTruthy();
    expect(screen.getByRole('heading', { name: 'Enforcer Logs' })).toBeTruthy();

    fireEvent.click(screen.getByRole('button', { name: 'Filter' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Thunder Logs' }));
    expect(replace).toHaveBeenCalledWith('/logs?name=thunder');
  });
});
