import { create } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { BlockExplorer } from '@/components/block-explorer';
import { CensorshipPage } from '@/components/censorship';
import { LatestBlocksCard, LatestTransactionsCard } from '@/components/latest-chain';
import { MempoolCard } from '@/components/mempool-card';
import { walletPasswordHeader } from '@/components/wallet-password';
import { BitcoinService } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import { BitwindowdService, type Block, BlockSchema, MempoolTransactionSchema } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { MempoolService } from '@/gen/mempool/v1/mempool_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { UtilsService } from '@/gen/utils/v1/utils_pb';
import { DecodedForm, NodeMode, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

const push = vi.fn();
let search = new URLSearchParams();
vi.mock('next/navigation', () => ({
  useRouter: () => ({ push, replace: vi.fn() }),
  usePathname: () => '/explorer',
  useSearchParams: () => search,
}));

afterEach(() => {
  cleanup();
  push.mockReset();
  search = new URLSearchParams();
});

const hex = (c: string) => c.repeat(64);

function block(height: number, txids: string[] = [hex('a'), hex('b')]): Block {
  return create(BlockSchema, {
    height,
    hash: hex(`${height}`),
    previousBlockHash: hex(`${height - 1}`),
    merkleRoot: hex('e'),
    bits: '207fffff',
    blockTime: timestampFromDate(new Date(2026, 11, 17, 12, height)),
    txids,
    txCount: txids.length,
    confirmations: 10 - height,
  });
}

const chain = [block(3), block(2), block(1)];

type Calls = { getBlock: unknown[]; decode: { input: string; blockHash: string }[]; merkle: string[][] };

function transports(calls: Calls) {
  const drivechaind = createRouterTransport(({ service }) => {
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    service(BitcoinService, {
      getBlock: (req) => {
        calls.getBlock.push(req.height ?? req.hash);
        if (req.height === 999) {
          throw new ConnectError('Block height out of range', Code.Internal);
        }
        return {
          hash: req.height === undefined ? req.hash : hex('9'),
          height: req.height ?? 9,
          txids: [hex('c')],
          merkleRoot: hex('c'),
          previousBlockHash: hex('8'),
        };
      },
      estimateSmartFee: (req) => ({ feeRate: req.confTarget < 6n ? 0.0002 : 0.0001, blocks: req.confTarget < 6n ? 2n : 6n }),
    });
    service(WalletManagerService, {
      decodeTransaction: (req) => {
        calls.decode.push({ input: req.input, blockHash: req.blockHash });
        return {
          form: DecodedForm.TXID,
          txid: req.input,
          version: 2,
          inputs: [{ prevTxid: hex('d'), prevVout: 0, valueSats: 1000n, address: 'bcrt1qin' }],
          outputs: [{ vout: 0, valueSats: 900n, address: 'bcrt1qout' }],
          hasFee: true,
          feeSats: 100n,
          feeRateSatVb: 1,
          vsizeVbytes: 100,
          sizeBytes: 120,
          weightWu: 400,
        };
      },
      getNodeMode: () => ({ mode: NodeMode.FULL }),
    });
    service(MempoolService, {
      async *watchStats() {
        yield {
          stats: {
            txCount: 3n,
            vsize: 685n,
            feeSats: 4916n,
            medianFeeRate: 7,
            buckets: [{}, {}, { txCount: 1n, vsize: 200n, feeSats: 800n }, {}, { txCount: 2n, vsize: 485n, feeSats: 4116n }],
          },
        };
        await new Promise(() => {});
      },
    });
  });
  return drivechaind;
}

function bitwindowdTransport(calls: Calls, extra: Partial<Record<string, unknown>> = {}) {
  return createRouterTransport(({ service }) => {
    service(BitwindowdService, {
      listBlocks: () => ({ recentBlocks: chain, hasMore: false }),
      async *watchRecentTransactions() {
        yield {
          transactions: [{ txid: hex('f'), feeSats: 1410n, virtualSize: 141, confirmedInBlock: 3, blockHash: hex('3') }],
        };
        await new Promise(() => {});
      },
      ...extra,
    });
    service(UtilsService, {
      calculateMerkleTree: (req) => {
        calls.merkle.push(req.txids);
        return { merkleRoot: hex('e'), levels: [{ level: 0, hashes: req.txids }, { level: 1, hashes: [hex('e')] }], formattedText: 'TREE' };
      },
    });
  });
}

function renderWith(node: React.ReactNode, extra: Partial<Record<string, unknown>> = {}) {
  const calls: Calls = { getBlock: [], decode: [], merkle: [] };
  render(
    <RpcProvider transport={transports(calls)} bitwindowdTransport={bitwindowdTransport(calls, extra)}>
      {node}
    </RpcProvider>,
  );
  return calls;
}

function phoneWidth() {
  return vi.spyOn(window, 'matchMedia').mockImplementation(
    (query: string) =>
      ({ matches: true, media: query, addEventListener: () => {}, removeEventListener: () => {} }) as unknown as MediaQueryList,
  );
}

const blockRows = () => within(screen.getByRole('table', { name: 'Blocks' })).getAllByRole('row').slice(1);

describe('BlockExplorer', () => {
  it('lists the blocks and opens a block, a transaction and the Merkle tree', async () => {
    const calls = renderWith(<BlockExplorer />);
    await waitFor(() => expect(blockRows()).toHaveLength(3));
    expect(blockRows()[0].textContent).toContain('3');

    fireEvent.click(blockRows()[1]);
    const panel = (await screen.findByText('Block Details')).closest('section') as HTMLElement;
    expect(within(panel).getByText(hex('2'))).toBeTruthy();
    expect(within(panel).getByText('0x207fffff')).toBeTruthy();

    const txRows = within(within(panel).getByRole('table', { name: 'Block transactions' })).getAllByRole('row').slice(1);
    expect(txRows).toHaveLength(2);
    fireEvent.click(txRows[1]);
    const dialog = await screen.findByRole('dialog', { name: 'Transaction' });
    await within(dialog).findByText('Transaction (by id)');
    expect(calls.decode).toEqual([{ input: hex('b'), blockHash: hex('2') }]);
    fireEvent.click(within(dialog).getByRole('tab', { name: 'Outputs (1)' }));
    expect(within(dialog).getByText('bcrt1qout')).toBeTruthy();
    fireEvent.click(within(dialog).getByRole('button', { name: 'Close' }));

    fireEvent.click(within(panel).getByRole('button', { name: 'View Merkle Tree' }));
    const merkle = await screen.findByRole('dialog', { name: 'Merkle Tree' });
    expect(await within(merkle).findByText('Merkle root matches block header ✓')).toBeTruthy();
    expect(calls.merkle).toEqual([[hex('a'), hex('b')]]);
  });

  it('searches by height and hash and shows a missing block', async () => {
    const calls = renderWith(<BlockExplorer />);
    await waitFor(() => expect(blockRows()).toHaveLength(3));
    const field = screen.getByLabelText('Block height or hash');

    fireEvent.change(field, { target: { value: ' 7 ' } });
    fireEvent.click(screen.getByRole('button', { name: 'Search' }));
    const panel = (await screen.findByText('Block Details')).closest('section') as HTMLElement;
    expect(within(panel).getByText('7', { selector: 'span.text-\\[28px\\]' })).toBeTruthy();

    fireEvent.change(field, { target: { value: hex('5') } });
    fireEvent.keyDown(field, { key: 'Enter' });
    expect((await screen.findAllByText(hex('5'))).length).toBeGreaterThan(0);

    fireEvent.change(field, { target: { value: '999' } });
    fireEvent.click(screen.getByRole('button', { name: 'Search' }));
    expect(await screen.findByText('No block at height 999.')).toBeTruthy();
    expect(calls.getBlock).toEqual([7, hex('5'), 999]);
  });

  it('opens the block of the link from the node when the list does not hold it', async () => {
    search = new URLSearchParams({ block: hex('9') });
    const calls = renderWith(<BlockExplorer />);
    const panel = (await screen.findByText('Block Details')).closest('section') as HTMLElement;
    expect(within(panel).getAllByText(hex('9')).length).toBeGreaterThan(0);
    expect(calls.getBlock).toEqual([hex('9')]);
  });

  it('loads a pasted transaction', async () => {
    const calls = renderWith(<BlockExplorer />);
    await waitFor(() => expect(blockRows()).toHaveLength(3));
    fireEvent.click(screen.getByRole('button', { name: 'Explorer menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Load transaction' }));
    const dialog = screen.getByRole('dialog', { name: 'Load Transaction' });
    fireEvent.change(within(dialog).getByLabelText('txid / transaction hex / base64 PSBT'), { target: { value: hex('d') } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Decode' }));
    await within(dialog).findByText('Transaction (by id)');
    expect(calls.decode).toEqual([{ input: hex('d'), blockHash: '' }]);
  });

  it('shows a list of blocks on a phone, and the panel in its place', async () => {
    const media = phoneWidth();
    try {
      renderWith(<BlockExplorer />);
      fireEvent.click(await screen.findByRole('button', { name: 'Block 2' }));
      await screen.findByText('Block Details');
      expect(screen.queryByRole('button', { name: 'Block 3' })).toBeNull();
      fireEvent.click(screen.getByRole('button', { name: 'Close' }));
      expect(await screen.findByRole('button', { name: 'Block 3' })).toBeTruthy();
      fireEvent.click(screen.getByRole('button', { name: 'Load transaction' }));
      expect(screen.getByRole('dialog', { name: 'Load Transaction' })).toBeTruthy();
    } finally {
      media.mockRestore();
    }
  });
});

describe('MempoolCard', () => {
  it('shows the stream stats, the fee buckets and one estimate per target', async () => {
    renderWith(<MempoolCard />);
    expect(await screen.findByText('685 vB')).toBeTruthy();
    expect(screen.getByText('7.0 szat/vB')).toBeTruthy();
    expect(screen.getByText('2-5')).toBeTruthy();
    expect(screen.getByText('10-20')).toBeTruthy();
    expect(await screen.findByText('20 minutes')).toBeTruthy();
    expect(screen.getByText('20.0 szat/vB')).toBeTruthy();
    expect(screen.getByText('1 hour')).toBeTruthy();
    expect(screen.getByText('10.0 szat/vB')).toBeTruthy();
  });
});

describe('Latest cards', () => {
  it('opens a block in the explorer and a transaction in the dialog', async () => {
    const calls = renderWith(
      <>
        <LatestBlocksCard />
        <LatestTransactionsCard />
      </>,
    );
    const blocks = screen.getByRole('table', { name: 'Latest Blocks' });
    await waitFor(() => expect(within(blocks).getAllByRole('row')).toHaveLength(4));
    fireEvent.click(within(blocks).getAllByRole('row')[2]);
    expect(push).toHaveBeenCalledWith(`/explorer?block=${hex('2')}`);

    const txs = screen.getByRole('table', { name: 'Latest Transactions' });
    fireEvent.click(await within(txs).findByText('1410'));
    await screen.findByRole('dialog', { name: 'Transaction' });
    await waitFor(() => expect(calls.decode).toEqual([{ input: hex('f'), blockHash: hex('3') }]));
  });
});

describe('CensorshipPage', () => {
  const now = new Date();
  const watch = (state: { enabled: boolean; headers: (string | null)[]; password: string }) => ({
    getMempoolWatchStatus: () => ({ enabled: state.enabled, running: state.enabled, tipHeight: 10, pendingCount: 2n }),
    listBlockStats: () => ({
      blocks: [5, 6, 7, 8, 9, 10].map((height) => ({ height, totalFeeSats: 1_000_000n, minFeeRate: 1 })),
    }),
    listMempoolTransactions: () => ({
      total: 2n,
      transactions: [
        create(MempoolTransactionSchema, {
          txid: hex('1'),
          feeRate: 2,
          vsize: 100,
          feeSats: 200n,
          firstSeenHeight: 9,
          firstSeen: timestampFromDate(now),
        }),
        create(MempoolTransactionSchema, {
          txid: hex('2'),
          feeRate: 50,
          vsize: 100,
          feeSats: 5000n,
          firstSeenHeight: 5,
          firstSeen: timestampFromDate(now),
        }),
      ],
    }),
    setMempoolWatch: (req: { enabled: boolean }, ctx: { requestHeader: Headers }) => {
      const header = ctx.requestHeader.get(walletPasswordHeader);
      state.headers.push(header);
      if (header !== btoa(state.password)) {
        throw new ConnectError('wrong wallet password', Code.PermissionDenied);
      }
      state.enabled = req.enabled;
      return {};
    },
    resetMempoolWatch: () => ({}),
  });

  it('ranks the mempool by score and raises the alarm', async () => {
    const state = { enabled: true, headers: [], password: 'pw' };
    renderWith(<CensorshipPage />, watch(state));
    expect(await screen.findByText('Watching at height 10 · 2 in the mempool')).toBeTruthy();
    expect(screen.getByText('Censorship alarm: 1 pending transaction scores above 100')).toBeTruthy();
    const rows = within(screen.getByRole('table', { name: 'Mempool transactions' })).getAllByRole('row').slice(1);
    expect(rows[0].textContent).toContain('2222222222');
    expect(rows[0].textContent).toContain('245.0');
  });

  it('starts the watcher with the wallet password', async () => {
    const state = { enabled: false, headers: [] as (string | null)[], password: 'pw' };
    renderWith(<CensorshipPage />, watch(state));
    expect(await screen.findByText('Not watching')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Start watching' }));
    const dialog = screen.getByRole('dialog', { name: 'Start watching' });
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'nope' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Start watching' }));
    expect(await within(dialog).findByText('Could not start the watcher: wrong wallet password')).toBeTruthy();
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'pw' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Start watching' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(state.headers).toEqual([btoa('nope'), btoa('pw')]);
    expect(await screen.findByText('Watching at height 10 · 2 in the mempool')).toBeTruthy();
  });
});
