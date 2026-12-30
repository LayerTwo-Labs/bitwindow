import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { WithdrawalBundleSchema } from '@/gen/drivechain/v1/drivechain_pb';
import { BinaryStatusMsgSchema } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletMetadataSchema } from '@/gen/walletmanager/v1/walletmanager_pb';
import {
  bundlePayout,
  nextSort,
  proposalHashError,
  proposalSlotError,
  proposalTitleError,
  proposalVersionError,
  sameWithdrawalHash,
  sortRows,
  sortWithdrawals,
  starterMnemonicText,
  startersOf,
  txidOrder,
  withdrawalRow,
} from '@/lib/sidechain-admin';

const m6Hex = [
  '02000000',
  '01',
  '00'.repeat(32),
  '00000000',
  '00',
  'ffffffff',
  '03',
  '0100000000000000',
  '0151',
  '0065cd1d00000000',
  `160014${'ab'.repeat(20)}`,
  '0000000000000000',
  '026a00',
  '00000000',
].join('');

const m6Witness = m6Hex.replace(/^02000000/, '020000000001');

const consensus = `${'00'.repeat(31)}ff`;
const txid = `ff${'00'.repeat(31)}`;

describe('proposal fields', () => {
  it('checks the slot', () => {
    expect(proposalSlotError('', [])).toBe('Slot number is required');
    expect(proposalSlotError('256', [])).toBe('Slot must be between 0 and 255');
    expect(proposalSlotError('-1', [])).toBe('Slot must be between 0 and 255');
    expect(proposalSlotError('1.5', [])).toBe('Slot must be between 0 and 255');
    expect(proposalSlotError('9', [{ slot: 9 }])).toBe('Slot 9 already has a pending proposal');
    expect(proposalSlotError('0', [{ slot: 9 }])).toBeNull();
  });

  it('checks the title, the version and the hashes', () => {
    expect(proposalTitleError('')).toBe('Title is required');
    expect(proposalTitleError('Thunder')).toBeNull();
    expect(proposalVersionError('')).toBeNull();
    expect(proposalVersionError('4294967295')).toBeNull();
    expect(proposalVersionError('4294967296')).toBe('Version must be a positive integer');
    expect(proposalVersionError('v1')).toBe('Version must be a positive integer');
    expect(proposalHashError('', 256)).toBeNull();
    expect(proposalHashError('ab', 256)).toBe('Hash must be 256 bits long');
    expect(proposalHashError('g'.repeat(40), 160)).toBe('Hash must contain only hexadecimal characters');
    expect(proposalHashError('A'.repeat(40), 160)).toBeNull();
  });
});

describe('sort', () => {
  it('flips the sorted column and sorts a new column ascending', () => {
    expect(nextSort({ column: 'a', ascending: true }, 'a')).toEqual({ column: 'a', ascending: false });
    expect(nextSort({ column: 'a', ascending: false }, 'b')).toEqual({ column: 'b', ascending: true });
  });

  it('sorts rows by the column value', () => {
    const rows = [{ n: 2 }, { n: 3 }, { n: 1 }];
    expect(sortRows(rows, { column: 'n', ascending: true }, (r) => r.n).map((r) => r.n)).toEqual([1, 2, 3]);
    expect(sortRows(rows, { column: 'n', ascending: false }, (r) => r.n).map((r) => r.n)).toEqual([3, 2, 1]);
    expect(rows.map((r) => r.n)).toEqual([2, 3, 1]);
  });
});

describe('withdrawal hashes', () => {
  it('reverses the byte order', () => {
    expect(txidOrder(consensus)).toBe(txid);
    expect(txidOrder(txidOrder(consensus))).toBe(consensus);
    expect(() => txidOrder('abc')).toThrow('64 hex characters');
  });

  it('matches a hash in either byte order', () => {
    expect(sameWithdrawalHash(consensus, txid)).toBe(true);
    expect(sameWithdrawalHash(consensus.toUpperCase(), consensus)).toBe(true);
    expect(sameWithdrawalHash(consensus, 'ee'.repeat(32))).toBe(false);
  });

  it('puts pending bundles first, then the newest', () => {
    const bundle = (m6id: string, status: string, blockHeight: number) =>
      create(WithdrawalBundleSchema, { m6id, status, blockHeight });
    const sorted = sortWithdrawals([bundle('a', 'succeeded', 30), bundle('b', 'pending', 10), bundle('c', 'failed', 20)]);
    expect(sorted.map((b) => b.m6id)).toEqual(['b', 'a', 'c']);
  });
});

describe('bundlePayout', () => {
  it('counts the outputs after the treasury output, except OP_RETURN', () => {
    expect(bundlePayout(m6Hex)).toEqual({ count: 1, totalSats: 500_000_000n });
    expect(bundlePayout(m6Witness)).toEqual({ count: 1, totalSats: 500_000_000n });
  });

  it('refuses bad hex', () => {
    expect(() => bundlePayout('')).toThrow('odd or zero length');
    expect(() => bundlePayout('abc')).toThrow('odd or zero length');
    expect(() => bundlePayout(m6Hex.slice(0, 120))).toThrow('ends too early');
  });
});

describe('withdrawalRow', () => {
  const sats = (n: bigint) => `${n} sats`;

  it('shows the votes of a pending bundle', () => {
    const bundle = create(WithdrawalBundleSchema, { status: 'pending', age: 2, maxAge: 10, transactionHex: m6Hex });
    expect(withdrawalRow(bundle, 3, 5, sats)).toMatchObject({
      status: 'Pending',
      age: '2',
      maxAge: '10',
      acks: '3 / 5',
      approved: 'No',
      paidOut: '1 × 500000000 sats',
    });
    expect(withdrawalRow(bundle, 5, 5, sats).approved).toBe('Yes');
    expect(withdrawalRow(bundle, null, 5, sats)).toMatchObject({ acks: '-', approved: '-' });
  });

  it('shows a done bundle with no votes', () => {
    const paid = create(WithdrawalBundleSchema, { status: 'succeeded', age: 4, maxAge: 10 });
    expect(withdrawalRow(paid, 4, 5, sats)).toMatchObject({ status: 'Paid out', age: '-', acks: '-', approved: 'Yes', paidOut: '-' });
    const failed = create(WithdrawalBundleSchema, { status: 'failed' });
    expect(withdrawalRow(failed, null, 5, sats)).toMatchObject({ status: 'Failed', approved: 'No' });
  });
});

describe('starters', () => {
  const binaries = [
    create(BinaryStatusMsgSchema, { name: 'bitcoind', displayName: 'Bitcoin Core', chainLayer: 1 }),
    create(BinaryStatusMsgSchema, { name: 'thunder', displayName: 'Thunder', chainLayer: 2, slot: 9 }),
    create(BinaryStatusMsgSchema, { name: 'zside', displayName: 'zSide', chainLayer: 2, slot: 98 }),
    create(BinaryStatusMsgSchema, { name: 'solana', displayName: 'Solana', chainLayer: 2, slot: 8 }),
    create(BinaryStatusMsgSchema, { name: 'bbc', displayName: 'Big Block Covenant', chainLayer: 2, slot: 1 }),
    create(BinaryStatusMsgSchema, { name: 'truthcoin', displayName: 'Truthcoin', chainLayer: 2, slot: 13 }),
  ];
  const wallet = create(WalletMetadataSchema, {
    masterMnemonic: 'master words',
    l1Mnemonic: 'l1 words',
    seedHasPassphrase: true,
    sidechains: [{ slot: 9, mnemonic: 'thunder words' }],
  });

  it('lists Master, the L1 starter and one starter per managed sidechain, in the managed order', () => {
    expect(startersOf(wallet, binaries, true)).toEqual([
      { name: 'Master', mnemonic: 'master words', layer: null, slot: null, hasPassphrase: true },
      { name: 'Bitcoin Core', mnemonic: 'l1 words', layer: 1, slot: null, hasPassphrase: true },
      { name: 'Thunder', mnemonic: 'thunder words', layer: 2, slot: 9, hasPassphrase: false },
      { name: 'Truthcoin', mnemonic: null, layer: 2, slot: 13, hasPassphrase: false },
      { name: 'ZSide', mnemonic: null, layer: 2, slot: 98, hasPassphrase: false },
      { name: 'Big Block Covenant', mnemonic: null, layer: 2, slot: 1, hasPassphrase: false },
    ]);
  });

  it('leaves out layer 2 on a network with no sidechains', () => {
    expect(startersOf(wallet, binaries, false).map((s) => s.name)).toEqual(['Master', 'Bitcoin Core']);
  });

  it('hides the words until a reveal', () => {
    const [master, , thunder, , zside] = startersOf(wallet, binaries, true);
    expect(starterMnemonicText(master, false)).toBe('•••••••••••• + passphrase');
    expect(starterMnemonicText(master, true)).toBe('master words + passphrase');
    expect(starterMnemonicText(thunder, true)).toBe('thunder words');
    expect(starterMnemonicText(zside, true)).toBe('No starter generated');
  });
});
