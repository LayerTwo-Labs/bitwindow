import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import {
  AddressType,
  type UnspentOutput,
  UnspentOutputSchema,
  WalletMetadataSchema,
} from '@/gen/walletmanager/v1/walletmanager_pb';
import {
  aboutPlanNotes,
  addressTypeFor,
  coinInputWeightUnits,
  coinScriptKind,
  consolidationBlockReason,
  consolidationSkipNotes,
  consolidationTargetVbytes,
  consolidationVbytes,
  destinationKindFor,
  dustThresholdFor,
  fallbackInputWeightUnits,
  isSelected,
  maxStandardTxVbytes,
  outputWeightUnits,
  planConsolidation,
  type ScriptKind,
} from '@/lib/consolidation';
import { hasSmallUtxos, utxoBuckets } from '@/lib/utxos';

const addresses: Record<Exclude<ScriptKind, 'unknown'>, string> = {
  p2pkh: '1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2',
  p2sh: '3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy',
  p2wpkh: 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4',
  p2wsh: 'bc1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3qccfmv3',
  p2tr: 'bc1p5d7rjq7g6rdk2yhzks9smlaqtedr4dekq08ge8ztwac72sfr9rusxg3297',
};

const backendWeightUnits: Record<Exclude<ScriptKind, 'unknown'>, number> = {
  p2pkh: 592,
  p2sh: 364,
  p2wpkh: 272,
  p2wsh: 418,
  p2tr: 231,
};

const kinds = Object.keys(addresses) as Exclude<ScriptKind, 'unknown'>[];

function coin(
  id: string,
  sats: number,
  {
    kind = 'p2wpkh',
    measured = true,
    safe = true,
  }: { kind?: Exclude<ScriptKind, 'unknown'>; measured?: boolean; safe?: boolean } = {},
): UnspentOutput {
  return create(UnspentOutputSchema, {
    txid: id,
    vout: 0,
    amountSats: BigInt(sats),
    address: addresses[kind],
    inputWeightUnits: measured ? backendWeightUnits[kind] : 0,
    safe,
  });
}

const coins = (count: number, sats: number, kind: Exclude<ScriptKind, 'unknown'> = 'p2wpkh') =>
  Array.from({ length: count }, (_, i) => coin(`tx${i}`, sats, { kind }));

describe('consolidationVbytes', () => {
  it('measures a segwit and a legacy transaction to the vbyte', () => {
    expect(
      consolidationVbytes({ inputCount: 2, inputWeightUnits: 544, hasWitness: true, destinationKind: 'p2tr' }),
    ).toBe(190);
    expect(
      consolidationVbytes({ inputCount: 2, inputWeightUnits: 1184, hasWitness: false, destinationKind: 'p2tr' }),
    ).toBe(349);
  });

  it('charges an empty witness for a legacy input in a segwit transaction', () => {
    const base = {
      inputCount: 8,
      inputWeightUnits: 4 * 272 + 4 * 592,
      hasWitness: true,
      destinationKind: 'p2tr' as const,
    };
    expect(consolidationVbytes({ ...base, witnessFreeInputCount: 4 }) - consolidationVbytes(base)).toBe(1);
  });

  it('widens the input count past 252 inputs', () => {
    const at = (inputCount: number) =>
      consolidationVbytes({ inputCount, inputWeightUnits: 252 * 272, hasWitness: true, destinationKind: 'p2tr' });
    expect(at(253) - at(252)).toBe(2);
  });
});

describe('coin kinds', () => {
  it('reads every kind from the address', () => {
    for (const kind of kinds) {
      expect(coinScriptKind(addresses[kind])).toBe(kind);
      expect(fallbackInputWeightUnits(kind)).toBe(backendWeightUnits[kind]);
    }
    expect(coinScriptKind('bcrt1q6njrk7dd474vdmp3lrewjy9e52tny879g56kyx')).toBe('p2wpkh');
    expect(coinScriptKind('mipcBbFg9gMiCh81Kj8tqqdgoZub1ZJRfn')).toBe('p2pkh');
    expect(coinScriptKind('2N2JD6wb56AFK4d9ppFTAMvcRZHdc2XBGwm')).toBe('p2sh');
    expect(coinScriptKind('who knows what this is')).toBe('unknown');
  });

  it('takes the measured weight before the fallback', () => {
    expect(
      coinInputWeightUnits(create(UnspentOutputSchema, { address: addresses.p2wpkh, inputWeightUnits: 999 })),
    ).toBe(999);
    expect(coinInputWeightUnits(coin('a', 1, { kind: 'p2tr', measured: false }))).toBe(231);
  });

  it('maps the wallet address type both ways', () => {
    expect(destinationKindFor(AddressType.SEGWIT)).toBe('p2wpkh');
    expect(destinationKindFor(AddressType.TAPROOT)).toBe('p2tr');
    expect(destinationKindFor(AddressType.LEGACY)).toBe('p2pkh');
    expect(addressTypeFor('p2pkh')).toBe(AddressType.LEGACY);
    const unknown = destinationKindFor(AddressType.UNSPECIFIED);
    expect(addressTypeFor(unknown)).toBe(AddressType.UNSPECIFIED);
    expect(outputWeightUnits(unknown)).toBe(outputWeightUnits('p2tr'));
  });
});

describe('planConsolidation', () => {
  it('sizes a mixed transaction from the weight of every coin', () => {
    const mixed = [
      coin('legacy', 500000, { kind: 'p2pkh' }),
      coin('nested', 500000, { kind: 'p2sh' }),
      coin('segwit', 500000),
      coin('taproot', 500000, { kind: 'p2tr' }),
    ];
    const batch = planConsolidation({ coins: mixed, feeRateSatPerVbyte: 1 }).batches[0];
    expect(batch.vbytes).toBe(
      consolidationVbytes({
        inputCount: 4,
        inputWeightUnits: 592 + 364 + 272 + 231,
        hasWitness: true,
        destinationKind: 'p2tr',
        witnessFreeInputCount: 1,
      }),
    );
  });

  it('holds every transaction below the target size and fits fewer legacy coins', () => {
    const plans = kinds.map((kind) => planConsolidation({ coins: coins(6000, 500000, kind), feeRateSatPerVbyte: 1 }));
    for (const plan of plans) {
      expect(plan.coinCount).toBe(6000);
      expect(plan.largestVbytes).toBeLessThanOrEqual(consolidationTargetVbytes);
      expect(plan.largestVbytes).toBeLessThanOrEqual(maxStandardTxVbytes);
    }
    const [legacy] = plans;
    const taproot = plans[kinds.indexOf('p2tr')];
    expect(legacy.batches[0].inputs.length).toBeLessThan(taproot.batches[0].inputs.length);
    expect(plans[kinds.indexOf('p2wpkh')].batches[0].vbytes + 68).toBeGreaterThan(consolidationTargetVbytes);
  });

  it('pays the fee out of the merged value', () => {
    const batch = planConsolidation({ coins: coins(10, 50000), feeRateSatPerVbyte: 3 }).batches[0];
    expect(batch.inputSats).toBe(500000);
    expect(batch.feeSats).toBe(batch.vbytes * 3);
    expect(batch.outputSats).toBe(batch.inputSats - batch.feeSats);
  });

  it('leaves out frozen, unconfirmed, unsized and too small coins', () => {
    const plan = planConsolidation({
      coins: [
        coin('a', 500000),
        coin('b', 500000),
        coin('cold', 500000),
        coin('payment', 500000, { safe: false }),
        coin('tree', 500000, { kind: 'p2tr', measured: false }),
        coin('legacy', 4000, { kind: 'p2pkh' }),
      ],
      feeRateSatPerVbyte: 40,
      frozenOutpoints: new Set(['cold:0']),
    });
    expect(plan.batches.map((b) => b.outpoints)).toEqual([['a:0', 'b:0']]);
    expect(plan.skipped.map((s) => [s.coin.txid, s.reason])).toEqual([
      ['cold', 'frozen'],
      ['payment', 'unconfirmed'],
      ['tree', 'unknownSize'],
      ['legacy', 'tooSmall'],
    ]);
    expect(consolidationSkipNotes(plan)).toEqual([
      '1 coin is frozen. The plan leaves it out.',
      '1 coin waits for its first confirmation. Another wallet sent it, so the plan leaves it out.',
      '1 coin carries a script BitWindow cannot size. A transaction that holds it could pass the size limit, so the plan leaves it out.',
      '1 coin is worth less than the fee to spend it. The plan leaves it out.',
    ]);
    expect(aboutPlanNotes(5)[2]).toBe(
      'BitWindow freezes each coin until its transaction confirms. The wallet holds 5 coins after this run. Run the flow again to merge them further.',
    );
  });

  it('refuses a single coin and moves a coin back for a lone tail', () => {
    const alone = planConsolidation({ coins: [coin('only', 100000)], feeRateSatPerVbyte: 1 });
    expect(alone.isEmpty).toBe(true);
    expect(consolidationSkipNotes(alone).at(-1)).toBe(
      'The plan leaves out 1 coin, because no other selected coin can merge with it. Select one more coin.',
    );

    const perTransaction = planConsolidation({ coins: coins(6000, 500000), feeRateSatPerVbyte: 1 }).batches[0].inputs
      .length;
    const plan = planConsolidation({ coins: coins(perTransaction + 1, 500000), feeRateSatPerVbyte: 1 });
    expect(plan.transactionCount).toBe(2);
    expect(plan.coinCount).toBe(perTransaction + 1);
    expect(plan.skippedFor('alone')).toEqual([]);
    expect(plan.batches[1].inputs).toHaveLength(2);
  });

  it('reads the dust limit from the destination kind', () => {
    const small = [coin('a', 300, { kind: 'p2tr' }), coin('b', 300, { kind: 'p2tr' })];
    const toTaproot = planConsolidation({ coins: small, feeRateSatPerVbyte: 1, destinationKind: 'p2tr' });
    expect(toTaproot.batches[0].outputSats).toBeGreaterThanOrEqual(dustThresholdFor('p2tr'));
    expect(planConsolidation({ coins: small, feeRateSatPerVbyte: 1, destinationKind: 'p2pkh' }).isEmpty).toBe(true);
    expect(planConsolidation({ coins: coins(3, 200), feeRateSatPerVbyte: 2 }).isEmpty).toBe(true);
  });

  it('refuses a fee rate below one', () => {
    expect(() => planConsolidation({ coins: coins(2, 100000), feeRateSatPerVbyte: 0 })).toThrow(
      'the fee rate must be 1 or more',
    );
  });
});

describe('selection and guards', () => {
  it('lets a tick beat the limit and never selects a held coin', () => {
    const small = coin('small', 1000);
    const big = coin('big', 1_000_000);
    const base = { held: new Set<string>(), overrides: new Map<string, boolean>(), limitSats: 5000 };
    expect(isSelected(small, { ...base, base: 'limit' })).toBe(true);
    expect(isSelected(big, { ...base, base: 'limit' })).toBe(false);
    expect(isSelected(big, { ...base, base: 'all' })).toBe(true);
    expect(isSelected(small, { ...base, base: 'none' })).toBe(false);
    expect(isSelected(big, { ...base, base: 'limit', overrides: new Map([['big:0', true]]) })).toBe(true);
    expect(isSelected(small, { ...base, base: 'all', held: new Set(['small:0']) })).toBe(false);
  });

  it('blocks a watch-only and a multisig wallet', () => {
    expect(consolidationBlockReason(undefined)).toBe('No wallet is active.');
    expect(consolidationBlockReason(create(WalletMetadataSchema, { watchOnly: true }))).toMatch(
      /^This wallet is watch-only/,
    );
    expect(consolidationBlockReason(create(WalletMetadataSchema, { multisig: {} }))).toMatch(/Multisig Lounge/);
    expect(consolidationBlockReason(create(WalletMetadataSchema, {}))).toBeNull();
  });

  it('finds small coins as the UTXOs tab does', () => {
    expect(hasSmallUtxos(utxoBuckets([coin('a', 50_000), coin('b', 60_000), coin('c', 900_000_000)]))).toBe(true);
    expect(hasSmallUtxos(utxoBuckets([coin('a', 50_000), coin('c', 900_000_000)]))).toBe(false);
    expect(hasSmallUtxos(utxoBuckets([coin('a', 50_000), coin('b', 60_000)]))).toBe(false);
  });
});
