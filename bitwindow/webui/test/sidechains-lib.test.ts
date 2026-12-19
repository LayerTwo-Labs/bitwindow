import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import {
  BinaryStatusMsgSchema,
  BinaryType,
  ChainSyncSchema,
  MainchainSyncPhase,
  SidechainType,
} from '@/gen/orchestrator/v1/orchestrator_pb';
import { sha256Hex } from '@/lib/sha256';
import {
  binaryTypeOf,
  chainColor,
  chainOfSlot,
  chainLayerText,
  chainPath,
  depositAddressError,
  depositAmountError,
  depositVisibleText,
  downloadFraction,
  downloadProgressText,
  formatDataSizeFromMB,
  formatDepositAddress,
  fundingWalletId,
  fundingWallets,
  madeByLayerTwoLabs,
  nodeStatus,
  parseDepositAddress,
  progressPercent,
  sidechainBinaries,
  sidechainName,
  shortHash,
  sidechainsOnNetwork,
} from '@/lib/sidechains';

describe('sha256Hex', () => {
  it('gives the standard digests', () => {
    expect(sha256Hex('')).toBe('e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
    expect(sha256Hex('abc')).toBe('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    expect(sha256Hex('a'.repeat(1000))).toBe('41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3');
    expect(sha256Hex('é')).toBe('4a99557e4033c3539de2eb65472017cad5f9557f7a0625a09f1c3f6e2ba69c4c');
  });
});

describe('deposit address', () => {
  it('adds the slot and the checksum', () => {
    expect(formatDepositAddress('abc', 9)).toBe('s9_abc_83dc3d');
  });

  it('reads a full, a short and a bare address', () => {
    expect(parseDepositAddress('s9_abc_83dc3d')).toEqual({ slot: 9, address: 'abc' });
    expect(parseDepositAddress('s9_abc')).toEqual({ slot: 9, address: 'abc' });
    expect(parseDepositAddress('abc')).toEqual({ slot: null, address: 'abc' });
  });

  it('refuses a bad checksum, slot or shape', () => {
    expect(parseDepositAddress('s9_abc_000000')).toBeNull();
    expect(parseDepositAddress('s256_abc')).toBeNull();
    expect(parseDepositAddress('s09_abc')).toBeNull();
    expect(parseDepositAddress('x9_abc')).toBeNull();
    expect(parseDepositAddress('s9__x')).toBeNull();
    expect(parseDepositAddress('s9_a_b_c')).toBeNull();
    expect(parseDepositAddress('')).toBeNull();
  });

  it('gives the Flutter errors', () => {
    const at = (address: string) => depositAddressError({ address, slot: 2, name: 'BitNames' });
    expect(at('')).toBe('Enter a deposit address');
    expect(at('a-b')).toBe('Invalid deposit address, use only letters, digits and _ (80 characters max)');
    expect(at('a'.repeat(81))).toBe('Invalid deposit address, use only letters, digits and _ (80 characters max)');
    expect(at('s2_abc_000000')).toBe('Invalid sidechain deposit address');
    expect(at(formatDepositAddress('abc', 9))).toBe('This address is for sidechain 9, not BitNames (slot 2)');
    expect(at(formatDepositAddress('abc', 2))).toBeNull();
    expect(at('abc')).toBeNull();
  });
});

describe('depositAmountError', () => {
  it('refuses dust after the sidechain fee and a zero fee', () => {
    const dust = 'Deposit must be more than 0.00001 BTC, and not dust after that sidechain fee';
    expect(depositAmountError({ amountSats: null, feeSats: 1n, symbol: 'BTC' })).toBe(dust);
    expect(depositAmountError({ amountSats: 1545n, feeSats: 1n, symbol: 'BTC' })).toBe(dust);
    expect(depositAmountError({ amountSats: 1546n, feeSats: 0n, symbol: 'BTC' })).toBe('Fee must be greater than 0');
    expect(depositAmountError({ amountSats: 1546n, feeSats: null, symbol: 'BTC' })).toBe('Fee must be greater than 0');
    expect(depositAmountError({ amountSats: 1546n, feeSats: 1n, symbol: 'BTC' })).toBeNull();
  });
});

describe('depositVisibleText', () => {
  it('follows the confirmations', () => {
    expect(depositVisibleText({ dropped: true, confirmations: 9 })).toBe('Dropped — deposit again');
    expect(depositVisibleText({ dropped: false, confirmations: 1 })).toBe('Not yet. Waiting for confirmations.');
    expect(depositVisibleText({ dropped: false, confirmations: 2 })).toBe('Ready for sidechain processing');
  });
});

describe('chain names', () => {
  it('maps binary names and sidechain types', () => {
    expect(binaryTypeOf('bitnames')).toBe(BinaryType.BITNAMES);
    expect(binaryTypeOf('zside')).toBe(BinaryType.ZSIDE);
    expect(binaryTypeOf('nope')).toBeNull();
    expect(binaryTypeOf('unspecified')).toBeNull();
    expect(sidechainName(SidechainType.TRUTHCOIN)).toBe('truthcoin');
    expect(chainPath('thunder')).toBe('/chain?name=thunder');
  });

  it('keeps layer 2 binaries with a slot, by slot', () => {
    const binaries = [
      create(BinaryStatusMsgSchema, { name: 'thunder', chainLayer: 2, slot: 9 }),
      create(BinaryStatusMsgSchema, { name: 'bitcoind', chainLayer: 1 }),
      create(BinaryStatusMsgSchema, { name: 'bitnames', chainLayer: 2, slot: 2 }),
      create(BinaryStatusMsgSchema, { name: 'other', chainLayer: 2 }),
    ];
    expect(sidechainBinaries(binaries).map((b) => b.name)).toEqual(['bitnames', 'thunder']);
  });

  it('knows the networks with sidechains', () => {
    expect(sidechainsOnNetwork('regtest')).toBe(true);
    expect(sidechainsOnNetwork('signet')).toBe(true);
    for (const id of ['', 'mainnet', 'bitcoin', 'testnet']) {
      expect(sidechainsOnNetwork(id)).toBe(false);
    }
  });
});

describe('progressPercent', () => {
  it('never shows 100% before the goal', () => {
    expect(progressPercent(5, 0)).toBe('—');
    expect(progressPercent(999, 1000)).toBe('99%');
    expect(progressPercent(500, 1000)).toBe('50%');
    expect(progressPercent(1000, 1000)).toBe('100%');
  });
});

describe('nodeStatus', () => {
  const binary = (fields: Parameters<typeof create<typeof BinaryStatusMsgSchema>>[1]) => create(BinaryStatusMsgSchema, fields);

  it('gives each state', () => {
    expect(nodeStatus(binary({ stopping: true, connected: true }))).toMatchObject({ label: 'Stopping' });
    expect(nodeStatus(binary({ initializing: true }))).toMatchObject({ label: 'Starting' });
    expect(nodeStatus(binary({ unavailable: 'No build' }))).toMatchObject({ label: 'Not available', detail: 'No build' });
    expect(nodeStatus(binary({ downloaded: true, startupError: 'boom' }))).toMatchObject({ label: 'Not running', detail: 'boom', tone: 'error' });
    expect(nodeStatus(binary({}))).toMatchObject({ label: 'Not downloaded' });
    expect(nodeStatus(binary({ downloaded: true }))).toMatchObject({ label: 'Not running', detail: 'Downloaded' });
  });

  it('shows the sync of a connected node', () => {
    const on = binary({ connected: true });
    expect(nodeStatus(on, create(ChainSyncSchema, { blocks: 1234, headers: 1234 }))).toMatchObject({
      label: 'Running',
      detail: 'block 1 234',
      tone: 'success',
    });
    expect(nodeStatus(on, create(ChainSyncSchema, { blocks: 1, headers: 4 }))).toMatchObject({ label: 'Syncing', detail: '25%' });
    expect(
      nodeStatus(on, create(ChainSyncSchema, { blocks: 999, headers: 1000, mainchainSyncPhase: MainchainSyncPhase.HEADERS })),
    ).toMatchObject({ label: 'Fetching mainchain headers', detail: '99.9%' });
  });
});

describe('chainOfSlot', () => {
  it('names the sidechain of each known slot', () => {
    expect(chainOfSlot(9)).toBe('thunder');
    expect(chainOfSlot(2)).toBe('bitnames');
    expect(chainOfSlot(98)).toBe('zside');
    expect(chainOfSlot(99)).toBe('photon');
    expect(chainOfSlot(15)).toBe('coinshift');
    expect(chainOfSlot(7)).toBe('');
  });
});

describe('chainColor', () => {
  it('tints a known chain and keeps the ink colours for the rest', () => {
    expect(chainColor('thunder')).toEqual({ icon: 'text-[#5c25ab]', badge: 'bg-[#5c25ab]/12 text-[#5c25ab]' });
    expect(chainColor('bbc')).toEqual({ icon: '', badge: 'bg-sunken text-ink-2' });
  });
});

describe('node downloads', () => {
  const binary = (fields: Parameters<typeof create<typeof BinaryStatusMsgSchema>>[1]) => create(BinaryStatusMsgSchema, fields);

  it('shows a download before any other state', () => {
    expect(nodeStatus(binary({ connected: true }), undefined, { mbDownloaded: 5, mbTotal: 10 })).toEqual({
      label: 'Downloading',
      detail: '50%',
      tone: 'warning',
    });
    expect(nodeStatus(binary({ downloaded: true }), undefined, { mbDownloaded: 5, mbTotal: -1 })).toMatchObject({
      label: 'Updating',
      detail: '—',
    });
  });

  it('formats sizes and progress as Flutter does', () => {
    expect(formatDataSizeFromMB(-1)).toBe('');
    expect(formatDataSizeFromMB(0.5)).toBe('512 KB');
    expect(formatDataSizeFromMB(7.25)).toBe('7.3 MB');
    expect(formatDataSizeFromMB(120.4)).toBe('120 MB');
    expect(formatDataSizeFromMB(2048)).toBe('2.00 GB');
    expect(downloadProgressText({ mbDownloaded: 3, mbTotal: 12 })).toBe('3.0 MB of 12 MB');
    expect(downloadProgressText({ mbDownloaded: 3, mbTotal: -1 })).toBe('3.0 MB so far (size unknown)');
    expect(downloadFraction({ mbDownloaded: 3, mbTotal: 12 })).toBe(0.25);
    expect(downloadFraction({ mbDownloaded: 3, mbTotal: -1 })).toBe(0);
  });

  it('marks the chains that Layer Two Labs did not make', () => {
    expect(madeByLayerTwoLabs('thunder')).toBe(true);
    expect(madeByLayerTwoLabs('bitnames')).toBe(true);
    expect(madeByLayerTwoLabs('bbc')).toBe(false);
    expect(madeByLayerTwoLabs('sidepot')).toBe(false);
  });

  it('shortens hashes and names layers', () => {
    expect(shortHash('a'.repeat(32) + 'b'.repeat(32))).toBe(`${'a'.repeat(16)}...${'b'.repeat(16)}`);
    expect([0, 1, 2].map(chainLayerText)).toEqual(['Utility', 'Layer 1', 'Layer 2']);
  });
});

describe('funding wallet', () => {
  const wallets = [
    { id: 'hot', watchOnly: false },
    { id: 'watch', watchOnly: true },
    { id: 'multi', watchOnly: false, multisig: {} },
    { id: 'other', watchOnly: false },
  ];

  it('keeps the wallets that sign alone', () => {
    expect(fundingWallets(wallets).map((w) => w.id)).toEqual(['hot', 'other']);
  });

  it('takes the picked wallet, else the active one, else the first', () => {
    const funding = fundingWallets(wallets);
    expect(fundingWalletId(funding, 'other', 'hot')).toBe('other');
    expect(fundingWalletId(funding, 'watch', 'hot')).toBe('hot');
    expect(fundingWalletId(funding, null, 'watch')).toBe('hot');
    expect(fundingWalletId(funding, null, 'other')).toBe('other');
    expect(fundingWalletId([], null, 'watch')).toBe('');
  });
});
