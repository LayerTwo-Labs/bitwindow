import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { type ReactNode, useState } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { ConsolePage } from '@/components/console';
import { LogsPage } from '@/components/logs';
import { walletPasswordHeader } from '@/components/wallet-password';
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

const right = btoa('pass');

function checkPassword(header: string | null) {
  if (header === null) {
    throw new ConnectError('enter the wallet password', Code.PermissionDenied);
  }
  if (header !== right) {
    throw new ConnectError('wrong wallet password', Code.PermissionDenied);
  }
}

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
  attempts: string[];
  core: { method: string; params: string; wallet: string }[];
  thunder: { method: string; params: string }[];
};

function drivechaind(calls: Calls, logs: Partial<Record<string, unknown>> = {}) {
  return createRouterTransport(({ service }) => {
    service(WalletManagerService, { getWalletStatus: () => ({ state: WalletState.UNLOCKED, encrypted: true }) });
    service(OrchestratorService, {
      coreRawCall: (req, ctx) => {
        calls.attempts.push(req.method);
        checkPassword(ctx.requestHeader.get(walletPasswordHeader));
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
      callRaw: (req, ctx) => {
        checkPassword(ctx.requestHeader.get(walletPasswordHeader));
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

const newCalls = (): Calls => ({ attempts: [], core: [], thunder: [] });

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
  it('runs a Core command with the wallet password and shows the error of a wrong one', async () => {
    const calls = newCalls();
    renderWith(<ConsolePage />, calls);
    const password = await screen.findByLabelText('Wallet password');

    fireEvent.change(password, { target: { value: 'nope' } });
    await run('getblockchaininfo');
    expect(await within(output()).findByText('Error: wrong wallet password')).toBeTruthy();

    fireEvent.change(password, { target: { value: 'pass' } });
    await run('getblockchaininfo');
    expect(
      await within(output()).findByText('{ "chain": "regtest", "blocks": 120, "fee": 0.00001000 }', {
        normalizer: (t) => t.replace(/\s+/g, ' ').trim(),
      }),
    ).toBeTruthy();
    expect(calls.core[0]).toEqual({ method: 'getblockchaininfo', params: '', wallet: '' });

    await run('-rpcwallet=miner getnewaddress "" bech32');
    expect(await within(output()).findByText('bcrt1qnew')).toBeTruthy();
    expect(calls.core.at(-1)).toEqual({ method: 'getnewaddress', params: '["","bech32"]', wallet: 'miner' });

    await run('notacommand');
    expect(await within(output()).findByText('Error: Method not found')).toBeTruthy();
    expect(within(output()).getAllByText('getblockchaininfo')).toHaveLength(2);
  });

  it('walks the history with the arrow keys and completes with tab', async () => {
    const calls = newCalls();
    renderWith(<ConsolePage />, calls);
    fireEvent.change(await screen.findByLabelText('Wallet password'), { target: { value: 'pass' } });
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
      coreRawCall: (req: { method: string }, ctx: { requestHeader: Headers }) => {
        checkPassword(ctx.requestHeader.get(walletPasswordHeader));
        if (req.method === 'help' && helps++ === 0) {
          throw new ConnectError('core is down', Code.Unavailable);
        }
        return { resultJson: req.method === 'help' ? JSON.stringify('getblockchaininfo\ngetblockcount') : '{}' };
      },
    });
    fireEvent.change(await screen.findByLabelText('Wallet password'), { target: { value: 'pass' } });
    await run('getblockcount');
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

  it('posts an enforcer-cli call to the bridge with the token and the password', async () => {
    const fetchMock = vi.spyOn(globalThis, 'fetch').mockImplementation(async (input, init) => {
      const headers = init?.headers as Record<string, string>;
      if (headers[walletPasswordHeader] !== right) {
        return new Response('{"code":"permission_denied","message":"wrong wallet password"}', { status: 403 });
      }
      expect(String(input)).toBe('/cusf.mainchain.v1.ValidatorService/GetChainTip');
      expect(headers.Authorization).toBe('Bearer tok');
      expect(init?.body).toBe('{}');
      return new Response('{"blockHeaderInfo":{"height":120}}', { status: 200 });
    });
    const calls = newCalls();
    renderWith(<ConsolePage />, calls);
    const password = await screen.findByLabelText('Wallet password');
    fireEvent.change(password, { target: { value: 'x' } });
    await run('enforcer-cli cusf.mainchain.v1.ValidatorService/GetChainTip');
    expect(await within(output()).findByText('Error: wrong wallet password')).toBeTruthy();
    expect(calls.attempts).toEqual([]);
    fireEvent.change(password, { target: { value: 'pass' } });
    await run('enforcer-cli cusf.mainchain.v1.ValidatorService/GetChainTip');
    expect(await within(output()).findByText(/"height": 120/)).toBeTruthy();
    await waitFor(() => expect(calls.core.map((c) => c.method)).toEqual(['help']));
    await run('enforcer-cli');
    expect(await within(output()).findByText('usage: enforcer-cli <Service/Method> [json_body]')).toBeTruthy();
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });
});

function fileStream(lines: string[][], calls: { names: string[]; passwords: (string | null)[] }) {
  return async function* (req: { name: string }, ctx: { requestHeader: Headers }) {
    calls.passwords.push(ctx.requestHeader.get(walletPasswordHeader));
    checkPassword(ctx.requestHeader.get(walletPasswordHeader));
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
  it('asks for the password, then streams the file log and the process output', async () => {
    const calls = { names: [] as string[], passwords: [] as (string | null)[] };
    const processNames: string[] = [];
    renderWith(<LogsPage />, newCalls(), {
      streamLogFile: fileStream([['2026-12-17T10:00:00Z UpdateTip: height=1', '[drivechaind] started']], calls),
      async *streamLogs(req: { name: string }, ctx: { requestHeader: Headers }) {
        checkPassword(ctx.requestHeader.get(walletPasswordHeader));
        processNames.push(req.name);
        yield { stream: 'stdout', line: `${req.name} out`, timestampUnix: 1n, runId: 'r', sequence: 1n };
        yield { stream: 'stderr', line: `${req.name} bad`, timestampUnix: 2n, runId: 'r', sequence: 2n };
        await new Promise(() => {});
      },
    });

    fireEvent.change(await screen.findByLabelText('Wallet password'), { target: { value: 'nope' } });
    fireEvent.click(screen.getByRole('button', { name: 'Show logs' }));
    expect(await screen.findByText('wrong wallet password')).toBeTruthy();
    expect(calls.passwords).toEqual([btoa('nope')]);

    fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: 'pass' } });
    fireEvent.click(screen.getByRole('button', { name: 'Show logs' }));
    const file = await screen.findByRole('log', { name: 'Bitwindow Logs file' });
    expect(await within(file).findByText('[drivechaind] started')).toBeTruthy();
    expect(within(file).getByText('UpdateTip: height=1')).toBeTruthy();
    expect(calls.names).toEqual(['bitwindowd']);

    fireEvent.click(screen.getByRole('tab', { name: 'Process Output' }));
    const proc = await screen.findByRole('log', { name: 'Bitwindow Logs process output' });
    expect(await within(proc).findByText('thunder out')).toBeTruthy();
    expect(within(proc).getByText('bitcoind bad')).toBeTruthy();
    expect(within(proc).getAllByText('ERR')).toHaveLength(3);
    expect(processNames.sort()).toEqual(['bitcoind', 'enforcer', 'thunder']);
  });

  it('shows a missing file and switches the log with the picker', async () => {
    search = new URLSearchParams({ name: 'enforcer' });
    const calls = { names: [] as string[], passwords: [] as (string | null)[] };
    renderWith(<LogsPage />, newCalls(), { streamLogFile: fileStream([], calls) });
    fireEvent.change(await screen.findByLabelText('Wallet password'), { target: { value: 'pass' } });
    fireEvent.click(screen.getByRole('button', { name: 'Show logs' }));
    expect(await screen.findByText('Log file not found.')).toBeTruthy();
    expect(screen.getByRole('heading', { name: 'Enforcer Logs' })).toBeTruthy();

    fireEvent.change(screen.getByLabelText('Log'), { target: { value: 'thunder' } });
    expect(replace).toHaveBeenCalledWith('/logs?name=thunder');
  });
});
