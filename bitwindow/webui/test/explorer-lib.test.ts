import { create } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { describe, expect, it } from 'vitest';
import { EstimateSmartFeeResponseSchema, GetBlockResponseSchema } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import {
  BlockSchema,
  type BlockStats,
  BlockStatsSchema,
  GetMempoolWatchStatusResponseSchema,
  type MempoolTransaction,
  MempoolTransactionSchema,
} from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { GetStatsResponseSchema } from '@/gen/mempool/v1/mempool_pb';
import {
  DecodedForm,
  DecodeTransactionResponseSchema,
  TransactionInputSchema,
} from '@/gen/walletmanager/v1/walletmanager_pb';
import {
  ageText,
  blockFromNode,
  blockPath,
  blockQuery,
  blockSearchError,
  blockTransactionOrder,
  decodedFeeRateText,
  decodedFeeText,
  decodedFormLabel,
  decodedSizeLines,
  decodedTotalInputText,
  decodeErrorText,
  inputAddressText,
  inputAmountText,
  mergeBlocks,
  merkleTxids,
  middleEllipsis,
  nextBlockHashText,
  previousOutputText,
  signedInputsText,
  txidTableEmptyText,
} from '@/lib/explorer';
import {
  bucketColorClass,
  bucketEdges,
  bucketLabel,
  bucketTooltip,
  distinctTargets,
  estimateLabel,
  feeEstimate,
  formatVsize,
  mempoolStats,
} from '@/lib/mempool';
import {
  alarmText,
  blocksEligible,
  blocksWaited,
  compactDuration,
  compareMempoolTx,
  isAlarmed,
  referenceFeeRateAt,
  scoreOf,
  waitedMs,
  watchEmptyText,
  watchStatusText,
} from '@/lib/mempool-watch';
import { fieldBytes, parseTransactionHex, TxParseError } from '@/lib/tx-bytes';

const coin = (sats: bigint) => `${sats} sats`;

describe('explorer logic', () => {
  it('reads a search as a height or a hash', () => {
    expect(blockQuery('  ')).toBeNull();
    expect(blockQuery(' 120 ')).toEqual({ height: 120 });
    expect(blockQuery('-1')).toEqual({ height: -1 });
    expect(blockQuery('00ab')).toEqual({ hash: '00ab' });
    expect(blockQuery('5'.repeat(64))).toEqual({ hash: '5'.repeat(64) });
    expect(blockQuery('2147483648')).toEqual({ hash: '2147483648' });
    expect(blockQuery('2147483647')).toEqual({ height: 2147483647 });
    expect(blockPath('ff')).toBe('/explorer?block=ff');
  });

  it('writes the Flutter search errors', () => {
    expect(blockSearchError('999', 'Block height out of range')).toBe('No block at height 999.');
    expect(blockSearchError('abc', 'Block not found')).toBe('No block with this hash.');
    expect(blockSearchError('abc', 'blockhash must be of length 64')).toBe('No block with this hash.');
    expect(blockSearchError('5', 'connection refused')).toBe(
      'Could not load the block. Make sure the node runs, and try again.',
    );
  });

  it('shortens long values in the middle', () => {
    expect(middleEllipsis('a'.repeat(10), 5)).toBe('a'.repeat(10));
    expect(middleEllipsis(`${'a'.repeat(6)}b${'c'.repeat(6)}`, 5)).toBe('aaaaa…ccccc');
  });

  it('maps a node block and merges the pages by height', () => {
    const node = create(GetBlockResponseSchema, {
      hash: 'h1',
      height: 7,
      txids: ['t1', 't2'],
      nextBlockHash: '',
      previousBlockHash: 'h0',
      bits: '207fffff',
    });
    const block = blockFromNode(node);
    expect(block.txCount).toBe(2);
    expect(block.previousBlockHash).toBe('h0');
    expect(nextBlockHashText(block)).toBe('None');
    expect(nextBlockHashText(create(BlockSchema, { nextBlockHash: 'h2' }))).toBe('h2');

    const b = (height: number) => create(BlockSchema, { height, hash: `h${height}` });
    expect(mergeBlocks([[b(9), b(8)], [b(8), b(7)], [b(10)]]).map((x) => x.height)).toEqual([10, 9, 8, 7]);
  });

  it('names the empty txid table', () => {
    expect(txidTableEmptyText(0)).toBe('No transactions in block');
    expect(txidTableEmptyText(1)).toBe('The hosted index lists 1 transaction in this block, but not their IDs');
    expect(txidTableEmptyText(3)).toBe('The hosted index lists 3 transactions in this block, but not their IDs');
  });

  it('writes the decode errors', () => {
    expect(decodeErrorText('input is not a valid tx')).toBe('Not a valid txid, transaction hex, or PSBT.');
    expect(decodeErrorText('no txindex')).toContain('Paste the raw transaction hex instead.');
    expect(decodeErrorText('tx not found')).toBe('That txid was not found in the active wallet or on chain.');
    expect(decodeErrorText('unavailable')).toContain('Could not reach the orchestrator.');
    expect(decodeErrorText('boom')).toBe('Could not decode this transaction. Check the input and try again.');
  });

  it('writes a decoded transaction', () => {
    const input = create(TransactionInputSchema, { prevTxid: 'ab'.repeat(32), prevVout: 1, valueSats: 5n, address: 'bcrt1q' });
    const tx = create(DecodeTransactionResponseSchema, {
      form: DecodedForm.TXID,
      inputs: [input],
      hasFee: true,
      feeSats: 141n,
      feeRateSatVb: 1,
      vsizeVbytes: 141,
      sizeBytes: 222,
      weightWu: 561,
      hasTotalInput: true,
      totalInputSats: 1000n,
      signedInputs: 1,
    });
    expect(decodedFormLabel(DecodedForm.TXID)).toBe('Transaction (by id)');
    expect(decodedFormLabel(DecodedForm.PSBT)).toBe('PSBT');
    expect(decodedFormLabel(DecodedForm.RAW_TX)).toBe('Raw transaction');
    expect(decodedFeeText(tx, coin)).toBe('141 sats');
    expect(decodedFeeRateText(tx, 'sat/vB')).toBe('1.00 sat/vB');
    expect(decodedTotalInputText(tx, coin)).toBe('1000 sats');
    expect(decodedSizeLines(tx)).toEqual([
      ['Size', '222 bytes'],
      ['Virtual Size', '141 vbytes'],
      ['Weight', '561 WU'],
    ]);
    expect(inputAmountText(input, coin)).toBe('5 sats');
    expect(inputAddressText(input)).toBe('bcrt1q');
    expect(previousOutputText(input)).toBe('abababab...:1');
    expect(signedInputsText(tx)).toBe('1/1 inputs signed');

    const unknown = create(DecodeTransactionResponseSchema, { inputs: [create(TransactionInputSchema, {})] });
    expect(decodedFeeText(unknown, coin)).toBe('Unknown');
    expect(decodedFeeRateText(unknown, 'sat/vB')).toBe('Unknown');
    expect(decodedTotalInputText(unknown, coin)).toBe('Unknown');
    expect(decodedSizeLines(unknown)[0]).toEqual(['Size', 'Unknown']);
    expect(inputAmountText(unknown.inputs[0], coin)).toBe('Unknown');
    expect(inputAddressText(unknown.inputs[0])).toBe('Unknown');

    const coinbaseInput = create(TransactionInputSchema, { isCoinbase: true });
    const coinbase = create(DecodeTransactionResponseSchema, { inputs: [coinbaseInput], hasFee: true });
    expect(decodedFeeText(coinbase, coin)).toBe('-');
    expect(decodedFeeRateText(coinbase, 'sat/vB')).toBe('-');
    expect(decodedTotalInputText(coinbase, coin)).toBe('-');
    expect(inputAmountText(coinbaseInput, coin)).toBe('N/A');
    expect(inputAddressText(coinbaseInput)).toBe('Coinbase');
    expect(previousOutputText(coinbaseInput)).toBe('Coinbase');
  });

  it('reads the Merkle tree txids', () => {
    const a = 'a'.repeat(64);
    const b = 'B'.repeat(64);
    expect(merkleTxids(' \n ')).toEqual({ error: 'Please enter transaction IDs (one per line)' });
    expect(merkleTxids(`${a}\n\n ${b} \n`)).toEqual({ txids: [a, b] });
    expect(merkleTxids(`${a}\nxyz`)).toEqual({ error: 'Invalid transaction ID format: xyz\n(must be 64 hex characters)' });
  });
});

const segwitTx =
  '020000000001010b52ad78aea57fb437b9638b92960daad2902abc826f0b019297c8ea448ed6d00100000000fdffffff0240a5ae02000000001600147e4eab787d2fa1c5130b072c84b100ec4c70592c7e2731010000000016001417e6c9bb3d898d50b912685f007376fb434adc6c0247304402203a78d43a30559e9f865dac0a253cbd3a8b678ef8cba09d59a232dcbe6a157b0e0220619b305834bafa286c1af1d1d7b3ca9a2941be1c41e67a5b0086ae5b5a7082d401210302da468230ce37a70c2feaedc0d6a14f593e3d3c9f66ee038b373778e7fba8487a000000';

describe('transaction byte parser', () => {
  it('labels each byte of a segwit transaction', () => {
    const parsed = parseTransactionHex(segwitTx.toUpperCase());
    expect(parsed.isSegwit).toBe(true);
    expect(parsed.inputCount).toBe(1);
    expect(parsed.outputCount).toBe(2);
    expect(fieldBytes(parsed.fields)).toBe(222);
    expect(parsed.fields[0]).toEqual({ offset: 0, hex: '02000000', label: 'Version', value: '2' });
    expect(parsed.fields[1].label).toBe('SegWit marker + flag');
    expect(parsed.fields[3]).toMatchObject({
      label: 'Input #0 prevout txid',
      value: 'd0d68e44eac89792010b6f82bc2a90d2aa0d96928b63b937b47fa5ae78ad520b',
    });
    expect(parsed.fields.find((f) => f.label === 'Output #0 value (sats)')?.value).toBe('45000000');
    expect(parsed.fields.at(-1)).toMatchObject({ label: 'Lock time', value: '122' });
  });

  it('refuses bad hex', () => {
    expect(() => parseTransactionHex(' ')).toThrow('empty transaction hex');
    expect(() => parseTransactionHex('abc')).toThrow('odd-length hex string');
    expect(() => parseTransactionHex('zz')).toThrow('non-hex characters in input');
    expect(() => parseTransactionHex(segwitTx.slice(0, 100))).toThrow(TxParseError);
    expect(() => parseTransactionHex(`${segwitTx}00`)).toThrow('1 trailing byte(s) after lock time');
    expect(() => parseTransactionHex('02000000fdffff')).toThrow('unexpected end of data: need 65535 byte(s), have 0');
  });
});

describe('mempool logic', () => {
  it('keeps the buckets that hold transactions', () => {
    expect(bucketEdges).toEqual([0, 1, 2, 5, 10, 20, 50, 100]);
    const stats = mempoolStats(
      create(GetStatsResponseSchema, {
        txCount: 3n,
        vsize: 685n,
        feeSats: 4916n,
        medianFeeRate: 7,
        buckets: [{ txCount: 0n }, { txCount: 0n }, { txCount: 1n, vsize: 200n, feeSats: 800n }, {}, {}, {}, {}, { txCount: 2n }],
      }),
    );
    expect(stats.txCount).toBe(3);
    expect(stats.feeBuckets.map(bucketLabel)).toEqual(['2-5', '100+']);
    expect(bucketTooltip(stats.feeBuckets[0], 'szats')).toBe('1 txs\n0.2 kB\n800 szats');
    expect(bucketColorClass(0)).toBe('bg-positive');
    expect(bucketColorClass(100)).toBe('bg-negative');
  });

  it('turns Core estimates into sat/vB, one per target', () => {
    expect(feeEstimate(create(EstimateSmartFeeResponseSchema, { feeRate: 0.0001, blocks: 2n }))).toEqual({
      blocks: 2,
      feeRate: 10,
    });
    expect(feeEstimate(create(EstimateSmartFeeResponseSchema, { feeRate: -1, blocks: 2n }))).toBeNull();
    expect(
      distinctTargets([{ blocks: 6, feeRate: 1 }, null, { blocks: 2, feeRate: 3 }, { blocks: 2, feeRate: 9 }]),
    ).toEqual([
      { blocks: 2, feeRate: 3 },
      { blocks: 6, feeRate: 1 },
    ]);
  });

  it('labels the confirm time and the size', () => {
    expect([2, 6, 9, 12, 144].map((blocks) => estimateLabel({ blocks, feeRate: 1 }))).toEqual([
      '20 minutes',
      '1 hour',
      '1 hour 30 minutes',
      '2 hours',
      '1 day',
    ]);
    expect([685, 1500, 999_994, 2_000_000].map(formatVsize)).toEqual(['685 vB', '1.50 kvB', '999.99 kvB', '2.00 MvB']);
  });
});

describe('mempool watch logic', () => {
  const stats = (rows: [number, bigint, number][]) =>
    new Map<number, BlockStats>(
      rows.map(([height, totalFeeSats, minFeeRate]) => [height, create(BlockStatsSchema, { height, totalFeeSats, minFeeRate })]),
    );
  const tx = (txid: string, feeRate: number, firstSeenHeight: number, seen = new Date(2026, 11, 17, 12, 0)) =>
    create(MempoolTransactionSchema, { txid, feeRate, firstSeenHeight, firstSeen: timestampFromDate(seen) });

  it('scores a transaction against F*', () => {
    const byHeight = stats([1, 2, 3, 4, 5, 6, 7, 8].map((h) => [h, h <= 2 ? 9_000_000n : 1_000_000n, 2]));
    expect(referenceFeeRateAt(byHeight, 8)).toBe(1);
    expect(referenceFeeRateAt(byHeight, 0)).toBeNull();
    const t = tx('a', 3, 5);
    expect(blocksWaited(t, 10)).toBe(5);
    expect(blocksWaited(t, 3)).toBe(0);
    expect(scoreOf(t, 1, 10)).toBe(10);
    expect(scoreOf(t, null, 10)).toBeNull();
    expect(isAlarmed(t, 1, 10)).toBe(false);
    expect(isAlarmed(tx('b', 30, 5), 1, 10)).toBe(true);
  });

  it('counts the blocks the fee rate met', () => {
    const byHeight = stats([
      [5, 0n, 1],
      [6, 0n, 2],
      [7, 0n, 4],
      [8, 0n, 2],
      [11, 0n, 1],
    ]);
    expect(blocksEligible(tx('a', 3, 5), byHeight, 10)).toBe(2);
  });

  it('writes a wait in its two largest units', () => {
    expect([0, 45, 854, 11_100, 93_600, 3_024_000].map((s) => compactDuration(s * 1000))).toEqual([
      '0s',
      '45s',
      '14m14s',
      '3h05m',
      '1d02h',
      '5w',
    ]);
    const now = new Date(2026, 11, 17, 12, 1);
    expect(waitedMs(tx('a', 1, 1), now)).toBe(60_000);
  });

  it('sorts by the key, then by fee rate, then by txid', () => {
    const now = new Date(2026, 11, 17, 13, 0);
    const ctx = { fstar: 1, eligible: new Map([['b', 4]]), tip: 10, now };
    const rows: MempoolTransaction[] = [tx('c', 2, 9), tx('a', 5, 9), tx('b', 5, 2)];
    const order = (sort: Parameters<typeof compareMempoolTx>[0], descending: boolean) =>
      [...rows].sort((x, y) => compareMempoolTx(sort, descending, ctx, x, y)).map((r) => r.txid);
    expect(order('score', true)).toEqual(['b', 'a', 'c']);
    expect(order('feeRate', false)).toEqual(['c', 'a', 'b']);
    expect(order('blocksEligible', true)).toEqual(['b', 'a', 'c']);
    expect(order('blocksWaited', false)).toEqual(['a', 'c', 'b']);
  });

  it('writes the status lines', () => {
    const status = (init: Parameters<typeof create<typeof GetMempoolWatchStatusResponseSchema>>[1]) =>
      create(GetMempoolWatchStatusResponseSchema, init);
    expect(watchStatusText(undefined)).toBe('Loading…');
    expect(watchStatusText(status({ enabled: false }))).toBe('Not watching');
    expect(watchStatusText(status({ enabled: true, error: 'rpc down' }))).toBe('Error: rpc down');
    expect(watchStatusText(status({ enabled: true }))).toBe('Starting…');
    expect(watchStatusText(status({ enabled: true, running: true, tipHeight: 125, pendingCount: 4n }))).toBe(
      'Watching at height 125 · 4 in the mempool',
    );
    expect(watchEmptyText(undefined, '')).toBe('Loading the mempool…');
    expect(watchEmptyText(status({ enabled: false }), '')).toBe('Start watching to record the mempool');
    expect(watchEmptyText(status({ enabled: true }), '')).toBe('The mempool is empty');
    expect(watchEmptyText(status({ enabled: true }), 'ab')).toBe('No transaction matches');
    expect(alarmText(1)).toBe('Censorship alarm: 1 pending transaction scores above 100');
    expect(alarmText(2)).toBe('Censorship alarm: 2 pending transactions score above 100');
  });
});

describe('block rows', () => {
  it('says the age of a block, and its day and clock after a day', () => {
    const now = new Date(2026, 11, 28, 12, 0);
    expect(ageText(new Date(2026, 11, 28, 11, 59, 30), now)).toBe('Now');
    expect(ageText(new Date(2026, 11, 28, 11, 59), now)).toBe('1 minute ago');
    expect(ageText(new Date(2026, 11, 28, 11, 4), now)).toBe('56 minutes ago');
    expect(ageText(new Date(2026, 11, 28, 9, 30), now)).toBe('2 hours ago');
    expect(ageText(new Date(2026, 11, 27, 9, 5), now)).toBe('Yesterday 09:05');
  });

  it('orders the transactions of a block by position or by id', () => {
    const txids = ['c', 'a', 'b'];
    expect(blockTransactionOrder(txids, false, true)).toEqual([0, 1, 2]);
    expect(blockTransactionOrder(txids, false, false)).toEqual([2, 1, 0]);
    expect(blockTransactionOrder(txids, true, true)).toEqual([1, 2, 0]);
    expect(blockTransactionOrder(txids, true, false)).toEqual([0, 2, 1]);
  });
});
