import { create } from '@bufbuild/protobuf';
import { timestampDate, timestampFromDate } from '@bufbuild/protobuf/wkt';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { Converter } from '@/components/converter';
import { GraffitiPage } from '@/components/graffiti';
import { HashCalculator } from '@/components/hash-calculator';
import { ChainMerchants } from '@/components/merchants';
import { encodeWalletPassword, walletPasswordHeader } from '@/components/wallet-password';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { type ListOPReturnRequest, MiscService, OPReturnSchema, OPReturnSort } from '@/gen/misc/v1/misc_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { ConvertFormat, type ConvertRequest, UtilsService } from '@/gen/utils/v1/utils_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { dayStart, defaultGraffitiSort, graffitiRequest, nextGraffitiSort, opReturnHex } from '@/lib/graffiti';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/graffiti',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
});

describe('graffiti lib', () => {
  it('turns the order on a second click, and starts a new column ascending except time', () => {
    expect(nextGraffitiSort(defaultGraffitiSort, 'time')).toEqual({ column: 'time', ascending: true });
    expect(nextGraffitiSort(defaultGraffitiSort, 'fee')).toEqual({ column: 'fee', ascending: true });
    expect(nextGraffitiSort({ column: 'fee', ascending: true }, 'time')).toEqual({ column: 'time', ascending: false });
  });

  it('reads the to day to its end', () => {
    const req = graffitiRequest({ search: ' hi ', from: '2026-12-01', to: '2026-12-18', sort: { column: 'message', ascending: true } });
    expect(req.search).toBe('hi');
    expect(timestampDate(req.from as never)).toEqual(new Date(2026, 11, 1));
    expect(timestampDate(req.to as never)).toEqual(new Date(2026, 11, 19));
    expect(req.sort).toBe(OPReturnSort.OP_RETURN_SORT_MESSAGE);
    expect(req.ascending).toBe(true);
    expect(graffitiRequest({ search: '', from: '', to: '', sort: defaultGraffitiSort }).from).toBeUndefined();
    expect(dayStart('2026-12-31', 1)).toEqual(new Date(2027, 0, 1));
  });

  it('encodes the message as UTF-8 hex', () => {
    expect(opReturnHex('hi ✓')).toBe('686920e29c93');
  });
});

describe('hash calculator', () => {
  it('hashes text as the user types, and checks hex', () => {
    render(<HashCalculator />);
    const results = screen.getByRole('list', { name: 'Hash results' });
    expect(within(results).queryByText('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad')).toBeNull();
    fireEvent.change(screen.getByLabelText('Input'), { target: { value: 'abc' } });
    expect(within(results).getByText('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad')).toBeTruthy();
    fireEvent.click(screen.getByRole('checkbox', { name: 'Hex' }));
    expect(screen.getByRole('alert').textContent).toBe('Input: Invalid length');
    fireEvent.change(screen.getByLabelText('Input'), { target: { value: '616263' } });
    expect(screen.queryByRole('alert')).toBeNull();
    expect(within(results).getByText('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad')).toBeTruthy();
  });

  it('shows HMAC rows with a key', () => {
    render(<HashCalculator />);
    fireEvent.click(screen.getByRole('checkbox', { name: 'HMAC' }));
    fireEvent.change(screen.getByLabelText('Input'), { target: { value: 'what do ya want for nothing?' } });
    fireEvent.change(screen.getByLabelText('Key'), { target: { value: 'Jefe' } });
    expect(screen.getByText('5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843')).toBeTruthy();
    expect(screen.queryByText('SHA256D:')).toBeNull();
  });
});

describe('converter', () => {
  it('sends the input to bitwindowd and shows the groups', async () => {
    const calls: ConvertRequest[] = [];
    const bitwindowd = createRouterTransport(({ service }) => {
      service(UtilsService, {
        convert: (req) => {
          calls.push(req);
          return {
            detected: ConvertFormat.HEX,
            encodings: [{ label: 'Base64', value: 'q80=' }],
            hashes: [],
            keys: [{ label: 'P2PKH', value: 'n1abc' }],
          };
        },
      });
    });
    const drivechaind = createRouterTransport(({ service }) => {
      service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    });
    render(
      <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
        <Converter />
      </RpcProvider>,
    );
    fireEvent.change(screen.getByLabelText('Input'), { target: { value: 'abcd' } });
    expect(await screen.findByText('q80=')).toBeTruthy();
    expect(screen.getByText('read as Hex')).toBeTruthy();
    expect(screen.getByRole('list', { name: 'Keys & Addresses' }).textContent).toContain('n1abc');
    expect(screen.queryByRole('list', { name: 'Hashes' })).toBeNull();
    expect(calls.at(-1)).toMatchObject({ input: 'abcd', format: ConvertFormat.AUTO });

    fireEvent.change(screen.getByRole('combobox', { name: 'Format' }), { target: { value: `${ConvertFormat.PASSPHRASE}` } });
    expect((screen.getByLabelText('Input') as HTMLInputElement).type).toBe('password');
    fireEvent.click(screen.getByRole('checkbox', { name: 'Show passphrase' }));
    expect((screen.getByLabelText('Input') as HTMLInputElement).type).toBe('text');
    await waitFor(() => expect(calls.at(-1)?.format).toBe(ConvertFormat.PASSPHRASE));
  });

  it('shows the error of a failed call', async () => {
    const bitwindowd = createRouterTransport(({ service }) => {
      service(UtilsService, {
        convert: () => {
          throw new ConnectError('down', Code.Unavailable);
        },
      });
    });
    const drivechaind = createRouterTransport(({ service }) => {
      service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    });
    render(
      <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
        <Converter />
      </RpcProvider>,
    );
    fireEvent.change(screen.getByLabelText('Input'), { target: { value: 'x' } });
    expect(await screen.findByText(/down/)).toBeTruthy();
  });
});

describe('graffiti explorer', () => {
  const good = encodeWalletPassword('secret');
  const row = (id: bigint, message: string) =>
    create(OPReturnSchema, {
      id,
      message,
      txid: `${id}`.repeat(64).slice(0, 64),
      height: 101,
      feeSats: 141n,
      createTime: timestampFromDate(new Date(2026, 11, 18, 9, 30)),
    });

  function setup() {
    const lists: ListOPReturnRequest[] = [];
    const sends: { opReturnHex: string; destinations: Record<string, bigint>; fee: number; header: string | null }[] = [];
    let rows = [row(1n, 'hello world')];
    const tips: string[] = [];
    let wake = () => {};
    const bitwindowd = createRouterTransport(({ service }) => {
      service(MiscService, {
        listOPReturn: (req) => {
          lists.push(req);
          return { opReturns: rows };
        },
      });
      service(BitwindowdService, {
        watchSyncInfo: async function* () {
          yield { info: { tipBlockHash: 'a' } };
          while (true) {
            const hash = tips.shift();
            if (hash === undefined) {
              await new Promise<void>((resolve) => {
                wake = resolve;
              });
            } else {
              yield { info: { tipBlockHash: hash } };
            }
          }
        },
      });
    });
    const drivechaind = createRouterTransport(({ service }) => {
      service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
      service(BitcoinConfService, {
        listNetworks: () => ({ networks: [{ network: 'regtest', isCurrent: true, explorerHost: '' }] }),
      });
      service(WalletManagerService, {
        getNewAddress: () => ({ address: 'bcrt1qown' }),
        sendTransaction: (req, ctx) => {
          const header = ctx.requestHeader.get(walletPasswordHeader);
          sends.push({ opReturnHex: req.opReturnHex, destinations: { ...req.destinations }, fee: req.feeRateSatPerVbyte, header });
          if (header !== good) {
            throw new ConnectError('wrong wallet password', Code.PermissionDenied);
          }
          return { txid: 'f'.repeat(64) };
        },
      });
    });
    render(
      <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
        <GraffitiPage />
      </RpcProvider>,
    );
    return {
      lists,
      sends,
      setRows: (next: ReturnType<typeof row>[]) => {
        rows = next;
      },
      tip: (hash: string) => {
        tips.push(hash);
        wake();
      },
    };
  }

  it('lists, sorts on the server and reads again on a new block', async () => {
    const fake = setup();
    expect(await screen.findByText('hello world')).toBeTruthy();
    expect(fake.lists[0]).toMatchObject({ sort: OPReturnSort.OP_RETURN_SORT_TIME, ascending: false });
    fireEvent.click(screen.getByRole('columnheader', { name: 'Fee' }));
    await waitFor(() => expect(fake.lists.at(-1)).toMatchObject({ sort: OPReturnSort.OP_RETURN_SORT_FEE, ascending: true }));
    fake.setRows([row(2n, 'new block graffiti'), row(1n, 'hello world')]);
    act(() => fake.tip('b'));
    expect(await screen.findByText('new block graffiti')).toBeTruthy();
  });

  it('searches after a pause', async () => {
    const fake = setup();
    await screen.findByText('hello world');
    fireEvent.change(screen.getByLabelText('Search'), { target: { value: ' hello ' } });
    await waitFor(() => expect(fake.lists.at(-1)?.search).toBe('hello'));
    fireEvent.click(screen.getByRole('button', { name: 'Clear' }));
    await waitFor(() => expect(fake.lists.at(-1)?.search).toBe(''));
  });

  it('broadcasts graffiti with the wallet password', async () => {
    const fake = setup();
    await screen.findByText('hello world');
    fireEvent.click(screen.getByRole('button', { name: 'New Graffiti' }));
    const dialog = screen.getByRole('dialog');
    const broadcast = within(dialog).getByRole('button', { name: 'Broadcast' }) as HTMLButtonElement;
    expect(broadcast.disabled).toBe(true);
    fireEvent.change(within(dialog).getByLabelText('Message'), { target: { value: 'gm' } });
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'wrong' } });
    fireEvent.click(broadcast);
    expect(await within(dialog).findByText(/Could not broadcast graffiti: .*wrong wallet password/)).toBeTruthy();
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'secret' } });
    fireEvent.click(broadcast);
    expect(await within(dialog).findByText('Graffiti broadcast')).toBeTruthy();
    expect(fake.sends.at(-1)).toEqual({ opReturnHex: '676d', destinations: { bcrt1qown: 10_000n }, fee: 1, header: good });
    expect((within(dialog).getByLabelText('Message') as HTMLTextAreaElement).value).toBe('');
    expect(within(dialog).getByRole('link', { name: 'View transaction' }).getAttribute('href')).toBe(
      `https://explorer.signet.drivechain.info/tx/${'f'.repeat(64)}`,
    );
  });
});

describe('chain merchants', () => {
  it('links each merchant in a new tab', () => {
    render(<ChainMerchants />);
    const link = screen.getByRole('link', { name: 'Bare Bitcoin' });
    expect(link.getAttribute('href')).toBe('https://barebitcoin.no');
    expect(link.getAttribute('target')).toBe('_blank');
    expect(link.getAttribute('rel')).toBe('noopener noreferrer');
    expect(screen.getAllByRole('link')).toHaveLength(4);
  });
});
