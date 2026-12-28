import { create } from '@bufbuild/protobuf';
import { MiningPoolSchema, MiningPoolShareSchema, MiningPoolWindow } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { CatalogPoolSchema, HashrateRange, TargetKind, TargetSchema, WorkMode } from '@/gen/stratum/v1/stratum_pb';
import { describe, expect, it } from 'vitest';
import {
  areaPaths,
  bestShareInfo,
  blockStatus,
  chartLabels,
  compactDuration,
  customKey,
  expectedSecondsToBlock,
  filterTargetItems,
  formatAgo,
  formatDifficulty,
  formatHashrate,
  networkHashrateText,
  formatPoolFee,
  formatShare,
  hashOf,
  hashrateInfo,
  leadingZeros,
  maxTarget,
  miningKind,
  parseInterval,
  parseMiningSettings,
  poolDescription,
  poolIdOfKey,
  poolsSubtitle,
  registryUrlOfKey,
  samePoolUrl,
  shareFor,
  soloDescription,
  soloKey,
  spellCount,
  targetDescription,
  targetItems,
  targetKey,
  targetOf,
  truncateMiddle,
  workModeLabel,
} from '@/lib/mining';

const share = (name: string, url: string, blockCount: number, part: number, feeBps = 0) =>
  create(MiningPoolShareSchema, {
    pool: create(MiningPoolSchema, { name, stratumUrl: url, feeBps }),
    blockCount,
    share: part,
  });

describe('miningKind', () => {
  it('gives Stratum on eCash, block generation on regtest and nothing elsewhere', () => {
    expect(miningKind('ecash')).toBe('stratum');
    expect(miningKind('regtest')).toBe('regtest');
    expect(miningKind('signet')).toBe('signet');
    expect(miningKind('mainnet')).toBeNull();
  });
});

describe('target keys', () => {
  it('maps a server target to a picker key and back', () => {
    expect(targetKey(undefined)).toBe(soloKey);
    expect(targetKey(create(TargetSchema, { kind: TargetKind.SOLO }))).toBe(soloKey);
    expect(targetKey(create(TargetSchema, { kind: TargetKind.POOL, poolId: 'bip300' }))).toBe('pool:bip300');
    expect(targetKey(create(TargetSchema, { kind: TargetKind.CUSTOM, url: 'x' }))).toBe(customKey);
    expect(poolIdOfKey('pool:bip300')).toBe('bip300');
    expect(poolIdOfKey(soloKey)).toBeNull();
    expect(registryUrlOfKey('registry:stratum+tcp://a:1')).toBe('stratum+tcp://a:1');
    expect(registryUrlOfKey('pool:bip300')).toBeNull();
    expect(targetDescription(soloKey)).toBe(soloDescription);
    expect(targetDescription('pool:bip300')).toBe(poolDescription);
  });
});

describe('pool helpers', () => {
  it('matches pool URLs with no regard to case, spaces or a trailing slash', () => {
    expect(samePoolUrl(' Stratum+tcp://A.example:3333/ ', 'stratum+tcp://a.example:3333')).toBe(true);
    expect(samePoolUrl('stratum+tcp://a:1', 'stratum+tcp://b:1')).toBe(false);
    expect(samePoolUrl('', '')).toBe(false);
  });

  it('formats shares, fees and block counts', () => {
    expect(formatShare(0.123)).toBe('12.3%');
    expect(formatPoolFee(200)).toBe('2%');
    expect(formatPoolFee(150)).toBe('1.5%');
    expect(poolsSubtitle(0, '')).toBe('No blocks recorded in this window yet.');
    expect(poolsSubtitle(1, 'mempool.space')).toBe(
      'Who mined the last 1 block, read from each coinbase. Pool list from mempool.space.',
    );
    expect(poolsSubtitle(7, '')).toBe('Who mined the last 7 blocks, read from each coinbase.');
  });

  it('finds the share of a stratum URL', () => {
    const shares = [share('A', 'stratum+tcp://a:1', 3, 0.3)];
    expect(shareFor(shares, 'STRATUM+TCP://a:1/')?.pool?.name).toBe('A');
    expect(shareFor(shares, ' ')).toBeNull();
  });

  it('lists solo, the pools with the most blocks first, and custom', () => {
    const catalog = [
      create(CatalogPoolSchema, {
        id: 'small',
        name: 'Small',
        url: 'stratum+tcp://small:1',
        fee: '1%',
        hashrate: 2e12,
      }),
      create(CatalogPoolSchema, { id: 'big', name: 'Big', url: 'stratum+tcp://big:1' }),
    ];
    const shares = [share('Big', 'stratum+tcp://big:1/', 5, 0.5), share('Other', 'stratum+tcp://other:1', 2, 0.2, 250)];
    const items = targetItems(catalog, shares, MiningPoolWindow.MINING_POOL_WINDOW_3D);

    expect(items.map((i) => i.value)).toEqual([
      soloKey,
      'pool:big',
      'registry:stratum+tcp://other:1',
      'pool:small',
      customKey,
    ]);
    expect(items[0].trailing).toEqual(['No fee']);
    expect(items[1].trailing).toEqual(['50% of blocks · 3 d']);
    expect(items[2].trailing).toEqual(['20% of blocks · 3 d', '2.5% fee']);
    expect(items[3].trailing).toEqual(['2.00 TH/s', '1% fee']);
    expect(filterTargetItems(items, ' OTHER ').map((i) => i.label)).toEqual(['Other']);
    expect(filterTargetItems(items, 'small:1').map((i) => i.label)).toEqual(['Small']);
    expect(filterTargetItems(items, '')).toHaveLength(5);
  });
});

describe('number formats', () => {
  it('formats a hashrate', () => {
    expect(formatHashrate(0)).toBe('0 H/s');
    expect(formatHashrate(500)).toBe('500 H/s');
    expect(formatHashrate(999.6)).toBe('1.00 KH/s');
    expect(formatHashrate(6.02e12)).toBe('6.02 TH/s');
  });

  it('formats a network hashrate in ZH/s from 1000 EH/s', () => {
    expect(networkHashrateText(6.02e18)).toBe('6.02 EH/s');
    expect(networkHashrateText(1.2e21)).toBe('1.20 ZH/s');
  });

  it('formats a difficulty', () => {
    expect(formatDifficulty(0)).toBe('0');
    expect(formatDifficulty(0.5)).toBe('0.500');
    expect(formatDifficulty(999)).toBe('999');
    expect(formatDifficulty(1.23e9)).toBe('1.23G');
  });

  it('formats a duration in its two largest units', () => {
    expect(compactDuration(0)).toBe('0s');
    expect(compactDuration(45)).toBe('45s');
    expect(compactDuration(854)).toBe('14m14s');
    expect(compactDuration(11100)).toBe('3h05m');
    expect(compactDuration(35 * 86400)).toBe('5w');
    expect(formatAgo(new Date(1000), new Date(61000))).toBe('1m ago');
  });

  it('gives the expected time to a block', () => {
    expect(expectedSecondsToBlock(1, 2 ** 32)).toBe(1);
    expect(expectedSecondsToBlock(1, 0)).toBeNull();
    expect(expectedSecondsToBlock(0, 1)).toBeNull();
  });

  it('gives the status of a found block', () => {
    expect(blockStatus(-1)).toBe('Orphaned');
    expect(blockStatus(5)).toBe('Immature · 5 of 100');
    expect(blockStatus(100)).toBe('Mature');
  });

  it('spells a count and cuts the middle of a long value', () => {
    expect(spellCount(7.33e12)).toBe('7.33 trillion');
    expect(spellCount(500)).toBe('500');
    expect(truncateMiddle('a'.repeat(17))).toBe('a'.repeat(17));
    expect(truncateMiddle(`${'a'.repeat(9)}${'b'.repeat(9)}`)).toBe('aaaaaaaa…bbbbbbbb');
  });

  it('labels a work mode', () => {
    expect(workModeLabel(WorkMode.MID)).toBe('Mid');
  });
});

describe('chart helpers', () => {
  it('gives five labels under the plot', () => {
    const points = [0, 1, 2, 3, 4, 5, 6, 7].map((i) => ({ time: new Date(2026, 11, 10 + i, 9, i) }));
    expect(chartLabels(points, HashrateRange.HOUR)).toEqual(['09:00', '09:02', '09:04', '09:06', '09:07']);
    expect(chartLabels(points, HashrateRange.WEEK)).toEqual(['10.12', '12.12', '14.12', '16.12', '17.12']);
    expect(chartLabels([], HashrateRange.DAY)).toEqual([]);
  });

  it('draws a line and the area under it', () => {
    expect(areaPaths([0, 1], 10, 4)).toEqual({
      line: 'M0.00,4.00L10.00,0.00',
      area: 'M0.00,4.00L10.00,0.00L10,4L0,4Z',
    });
    expect(areaPaths([1], 10, 4)).toBeNull();
  });
});

describe('form input', () => {
  it('parses the mining settings and gives the first error', () => {
    expect(parseMiningSettings({ port: '3333', threads: '8', minDifficulty: '' })).toEqual({
      port: 3333,
      threads: 8,
      minDifficulty: 0,
    });
    expect(parseMiningSettings({ port: '0', threads: '8', minDifficulty: '' })).toEqual({
      error: 'The port must be a number from 1 to 65535',
    });
    expect(parseMiningSettings({ port: '3333', threads: '0', minDifficulty: '' })).toEqual({
      error: 'The thread count must be 1 or more',
    });
    expect(parseMiningSettings({ port: '3333', threads: '2', minDifficulty: '-1' })).toEqual({
      error: 'The minimum difficulty must be a number of 0 or more',
    });
  });

  it('parses the auto-mine interval', () => {
    expect(parseInterval(' 5 ')).toBe(5);
    expect(parseInterval('0')).toBe(1);
    expect(parseInterval('abc')).toBeNull();
    expect(parseInterval('')).toBeNull();
  });
});

describe('mining words', () => {
  it('turns a difficulty into a target and its zeros', () => {
    expect(targetOf(1)).toBe(maxTarget);
    expect(hashOf(maxTarget)).toBe(`00000000ffff${'0'.repeat(52)}`);
    expect(leadingZeros(1)).toBe(8);
    expect(leadingZeros(65536)).toBe(12);
  });

  it('explains the hashrate', () => {
    expect(hashrateInfo(0, 1e15, 1)).toBe('How many guesses per second your miners make. No miner is connected.');
    expect(hashrateInfo(2 ** 32, 1e15, 1)).toBe(
      'How many guesses per second your miners make. 4.29 GH/s is 4.29 billion guesses each second. The whole network makes 1.00 PH/s, so your miner is expected to find a block every 1s.',
    );
  });

  it('explains the best share', () => {
    expect(bestShareInfo(65536, true, 1)).toBe(
      'The closest your miner came to a block. Your best guess reached 12 zeros, and it won a block.',
    );
    expect(bestShareInfo(1, false, 65536)).toBe(
      'The closest your miner came to a block. To win, your miner must produce a hash that starts with at least 12 zeros. Your best guess started with 8.',
    );
  });
});
