import { AddressType, type UnspentOutput, type WalletMetadata } from '@/gen/walletmanager/v1/walletmanager_pb';
import { utxoKey } from '@/lib/utxos';

/** The script kind of the address that holds a coin. */
export type ScriptKind = 'p2pkh' | 'p2sh' | 'p2wpkh' | 'p2wsh' | 'p2tr' | 'unknown';

/** The largest weight one input of this kind costs, for a coin the backend did not size. */
export function fallbackInputWeightUnits(kind: ScriptKind): number {
  switch (kind) {
    case 'p2pkh':
      return 592;
    case 'p2sh':
      return 364;
    case 'p2wpkh':
      return 272;
    case 'p2wsh':
      return 418;
    case 'p2tr':
      return 231;
    case 'unknown':
      return 592;
  }
}

export function outputWeightUnits(kind: ScriptKind): number {
  switch (kind) {
    case 'p2pkh':
      return 4 * (8 + 1 + 25);
    case 'p2sh':
      return 4 * (8 + 1 + 23);
    case 'p2wpkh':
      return 4 * (8 + 1 + 22);
    default:
      return 4 * (8 + 1 + 34);
  }
}

/** The output kind a wallet of this address type receives to. An unknown type takes the widest output. */
export function destinationKindFor(type: AddressType | undefined): ScriptKind {
  switch (type) {
    case AddressType.SEGWIT:
      return 'p2wpkh';
    case AddressType.TAPROOT:
      return 'p2tr';
    case AddressType.LEGACY:
      return 'p2pkh';
    default:
      return 'unknown';
  }
}

/** The address type to ask the backend for, so the send matches the plan. */
export function addressTypeFor(kind: ScriptKind): AddressType {
  switch (kind) {
    case 'p2wpkh':
      return AddressType.SEGWIT;
    case 'p2tr':
      return AddressType.TAPROOT;
    case 'p2pkh':
      return AddressType.LEGACY;
    default:
      return AddressType.UNSPECIFIED;
  }
}

const versionAndLocktimeWeight = 4 * 8;
const segwitMarkerWeight = 2;

/** Bitcoin Core relays no transaction above this size. */
export const maxStandardTxVbytes = 100000;

/** The planner stops a transaction here, below the standard limit. */
export const consolidationTargetVbytes = 98000;

export function dustThresholdFor(kind: ScriptKind): number {
  switch (kind) {
    case 'p2pkh':
      return 546;
    case 'p2sh':
      return 540;
    case 'p2wpkh':
      return 294;
    case 'p2wsh':
    case 'p2tr':
      return 330;
    case 'unknown':
      return 546;
  }
}

export function compactSizeLength(value: number): number {
  if (value < 0xfd) {
    return 1;
  }
  if (value <= 0xffff) {
    return 3;
  }
  return value <= 0xffffffff ? 5 : 9;
}

export function coinScriptKind(address: string): ScriptKind {
  const lower = address.toLowerCase();
  if (lower.startsWith('bc1p') || lower.startsWith('tb1p') || lower.startsWith('bcrt1p')) {
    return 'p2tr';
  }
  if (lower.startsWith('bc1q') || lower.startsWith('tb1q') || lower.startsWith('bcrt1q')) {
    return lower.length >= 60 ? 'p2wsh' : 'p2wpkh';
  }
  if (address.startsWith('1') || address.startsWith('m') || address.startsWith('n')) {
    return 'p2pkh';
  }
  if (address.startsWith('3') || address.startsWith('2')) {
    return 'p2sh';
  }
  return 'unknown';
}

/** True when no number bounds what the coin costs to spend. */
export function coinSizeIsUnknown(coin: UnspentOutput): boolean {
  if (coin.inputWeightUnits > 0) {
    return false;
  }
  const kind = coinScriptKind(coin.address);
  return kind === 'p2tr' || kind === 'unknown';
}

export function coinInputWeightUnits(coin: UnspentOutput): number {
  return coin.inputWeightUnits > 0 ? coin.inputWeightUnits : fallbackInputWeightUnits(coinScriptKind(coin.address));
}

export function coinHasWitness(coin: UnspentOutput): boolean {
  const kind = coinScriptKind(coin.address);
  return kind === 'p2sh' || kind === 'p2wpkh' || kind === 'p2wsh' || kind === 'p2tr';
}

/** The virtual size of a transaction that spends the inputs into one output. */
export function consolidationVbytes(input: {
  inputCount: number;
  inputWeightUnits: number;
  hasWitness: boolean;
  destinationKind: ScriptKind;
  witnessFreeInputCount?: number;
}): number {
  let weight = versionAndLocktimeWeight;
  weight += 4 * compactSizeLength(input.inputCount);
  weight += 4 * compactSizeLength(1);
  if (input.hasWitness) {
    weight += segwitMarkerWeight;
    weight += input.witnessFreeInputCount ?? 0;
  }
  weight += input.inputWeightUnits;
  weight += outputWeightUnits(input.destinationKind);
  return Math.floor((weight + 3) / 4);
}

const sats = (coin: UnspentOutput) => Number(coin.amountSats);

/** One consolidation transaction: many coins in, one coin out. */
export class ConsolidationBatch {
  constructor(
    readonly inputs: UnspentOutput[],
    readonly feeRateSatPerVbyte: number,
    readonly destinationKind: ScriptKind = 'p2tr',
  ) {}

  get vbytes(): number {
    return consolidationVbytes({
      inputCount: this.inputs.length,
      inputWeightUnits: this.inputs.reduce((sum, u) => sum + coinInputWeightUnits(u), 0),
      hasWitness: this.inputs.some(coinHasWitness),
      destinationKind: this.destinationKind,
      witnessFreeInputCount: this.inputs.filter((u) => !coinHasWitness(u)).length,
    });
  }

  get feeSats(): number {
    return this.vbytes * this.feeRateSatPerVbyte;
  }

  get inputSats(): number {
    return this.inputs.reduce((sum, u) => sum + sats(u), 0);
  }

  get outputSats(): number {
    return this.inputSats - this.feeSats;
  }

  get outpoints(): string[] {
    return this.inputs.map(utxoKey);
  }
}

export type SkipReason = 'frozen' | 'unconfirmed' | 'unknownSize' | 'tooSmall' | 'alone';

export const skipReasons: SkipReason[] = ['frozen', 'unconfirmed', 'unknownSize', 'tooSmall', 'alone'];

export type ConsolidationSkip = { coin: UnspentOutput; reason: SkipReason };

export class ConsolidationPlan {
  constructor(
    readonly batches: ConsolidationBatch[],
    readonly skipped: ConsolidationSkip[],
    readonly feeRateSatPerVbyte: number,
  ) {}

  get isEmpty(): boolean {
    return this.batches.length === 0;
  }

  get transactionCount(): number {
    return this.batches.length;
  }

  get coinCount(): number {
    return this.batches.reduce((sum, b) => sum + b.inputs.length, 0);
  }

  get largestVbytes(): number {
    return this.batches.reduce((largest, b) => Math.max(largest, b.vbytes), 0);
  }

  get totalFeeSats(): number {
    return this.batches.reduce((sum, b) => sum + b.feeSats, 0);
  }

  get totalOutputSats(): number {
    return this.batches.reduce((sum, b) => sum + b.outputSats, 0);
  }

  skippedFor(reason: SkipReason): UnspentOutput[] {
    return this.skipped.filter((s) => s.reason === reason).map((s) => s.coin);
  }
}

/** Splits the coins into transactions that each stay below the target size. */
export function planConsolidation(input: {
  coins: UnspentOutput[];
  feeRateSatPerVbyte: number;
  frozenOutpoints?: Set<string>;
  destinationKind?: ScriptKind;
}): ConsolidationPlan {
  const feeRate = input.feeRateSatPerVbyte;
  if (feeRate < 1) {
    throw new Error('the fee rate must be 1 or more');
  }
  const frozen = input.frozenOutpoints ?? new Set<string>();
  const destination = input.destinationKind ?? 'p2tr';
  const skipped: ConsolidationSkip[] = [];
  const spendable: UnspentOutput[] = [];

  for (const coin of input.coins) {
    if (frozen.has(utxoKey(coin))) {
      skipped.push({ coin, reason: 'frozen' });
      continue;
    }
    if (!coin.safe) {
      skipped.push({ coin, reason: 'unconfirmed' });
      continue;
    }
    const ownCost = Math.floor((coinInputWeightUnits(coin) + 3) / 4) * feeRate;
    if (coinSizeIsUnknown(coin)) {
      skipped.push({ coin, reason: 'unknownSize' });
      continue;
    }
    if (sats(coin) <= ownCost) {
      skipped.push({ coin, reason: 'tooSmall' });
      continue;
    }
    spendable.push(coin);
  }

  spendable.sort((a, b) => sats(a) - sats(b));

  const batches: ConsolidationBatch[] = [];
  const batchOf = (inputs: UnspentOutput[]) => new ConsolidationBatch(inputs, feeRate, destination);
  const dust = dustThresholdFor(destination);
  let current: UnspentOutput[] = [];
  let currentWeight = 0;
  let currentHasWitness = false;
  let currentWitnessFree = 0;

  const flush = () => {
    if (current.length === 0) {
      return;
    }
    if (current.length === 1 && batches.length > 0) {
      const previous = batches[batches.length - 1];
      if (previous.inputs.length >= 3) {
        const trimmed = batchOf(previous.inputs.slice(0, -1));
        const tail = batchOf([previous.inputs[previous.inputs.length - 1], ...current]);
        if (trimmed.outputSats >= dust && tail.outputSats >= dust) {
          batches[batches.length - 1] = trimmed;
          current = tail.inputs;
        }
      }
    }
    if (current.length >= 2) {
      const batch = batchOf(current);
      if (batch.outputSats >= dust) {
        batches.push(batch);
      } else {
        skipped.push(...current.map((coin) => ({ coin, reason: 'tooSmall' as const })));
      }
    } else {
      skipped.push(...current.map((coin) => ({ coin, reason: 'alone' as const })));
    }
    current = [];
    currentWeight = 0;
    currentHasWitness = false;
    currentWitnessFree = 0;
  };

  for (const coin of spendable) {
    const weight = coinInputWeightUnits(coin);
    const witness = coinHasWitness(coin);
    const wouldBe = consolidationVbytes({
      inputCount: current.length + 1,
      inputWeightUnits: currentWeight + weight,
      hasWitness: currentHasWitness || witness,
      destinationKind: destination,
      witnessFreeInputCount: currentWitnessFree + (witness ? 0 : 1),
    });
    if (current.length > 0 && wouldBe > consolidationTargetVbytes) {
      flush();
    }
    current.push(coin);
    currentWeight += weight;
    currentHasWitness = currentHasWitness || witness;
    if (!witness) {
      currentWitnessFree++;
    }
  }
  flush();

  return new ConsolidationPlan(batches, skipped, feeRate);
}

/** Why consolidation cannot run on the wallet, or null when it can. */
export function consolidationBlockReason(wallet: WalletMetadata | undefined): string | null {
  if (!wallet) {
    return 'No wallet is active.';
  }
  if (wallet.watchOnly) {
    return 'This wallet is watch-only. It holds no private key, so BitWindow cannot sign a consolidation.';
  }
  if (wallet.multisig) {
    return (
      'This wallet is a multisig wallet. Each transaction needs a signature from every cosigner, ' +
      'so build the transaction in the Multisig Lounge instead.'
    );
  }
  return null;
}

/** "1 coin" or "N coins". */
export const coinCountText = (count: number) => (count === 1 ? '1 coin' : `${count} coins`);

/** "1 transaction" or "N transactions". */
export const transactionCountText = (count: number) => (count === 1 ? '1 transaction' : `${count} transactions`);

function skipNote(reason: SkipReason, count: number): string {
  const one = count === 1;
  switch (reason) {
    case 'frozen':
      return one ? '1 coin is frozen. The plan leaves it out.' : `${count} coins are frozen. The plan leaves them out.`;
    case 'unconfirmed':
      return one
        ? '1 coin waits for its first confirmation. Another wallet sent it, so the plan leaves it out.'
        : `${count} coins wait for their first confirmation. Another wallet sent them, so the plan leaves them out.`;
    case 'tooSmall':
      return one
        ? '1 coin is worth less than the fee to spend it. The plan leaves it out.'
        : `${count} coins are worth less than the fee to spend them. The plan leaves them out.`;
    case 'unknownSize':
      return one
        ? '1 coin carries a script BitWindow cannot size. A transaction that holds it could pass the size limit, so the plan leaves it out.'
        : `${count} coins carry a script BitWindow cannot size. A transaction that holds them could pass the size limit, so the plan leaves them out.`;
    case 'alone':
      return `The plan leaves out ${coinCountText(count)}, because no other selected coin can merge with ${one ? 'it' : 'them'}. Select one more coin.`;
  }
}

/** One note for each reason the plan leaves a selected coin out. */
export function consolidationSkipNotes(plan: ConsolidationPlan): string[] {
  return skipReasons.flatMap((reason) => {
    const count = plan.skippedFor(reason).length;
    return count > 0 ? [skipNote(reason, count)] : [];
  });
}

/** The notes under the plan. coinsAfter counts the coins the wallet holds after every transaction confirms. */
export function planNotes(plan: ConsolidationPlan, coinsAfter: number): string[] {
  return [
    'A new address for each transaction. Every address belongs to this wallet.',
    `A transaction stops at ${consolidationTargetVbytes} vB, below the ${maxStandardTxVbytes} vB standard limit. ` +
      'A legacy coin takes more space than a taproot coin, so the size caps a transaction, not the coin count.',
    'BitWindow freezes each coin until its transaction confirms. ' +
      `The wallet holds ${coinCountText(coinsAfter)} after this run. ` +
      'Run the flow again to merge them further.',
    ...consolidationSkipNotes(plan),
  ];
}

/** The values the size slider steps through, in sats. */
export const limitSteps = [1000, 5000, 10000, 50000, 100000, 500000, 1000000, 5000000, 10000000, 100000000];

export const feeRates = [1, 2, 5, 10, 20, 50];

export type SelectionBase = 'limit' | 'all' | 'none';

/** The limit picks the coins. A tick or an untick beats the limit. A held coin is never selected. */
export function isSelected(
  coin: UnspentOutput,
  input: { held: Set<string>; overrides: Map<string, boolean>; base: SelectionBase; limitSats: number },
): boolean {
  const key = utxoKey(coin);
  if (input.held.has(key)) {
    return false;
  }
  const override = input.overrides.get(key);
  if (override !== undefined) {
    return override;
  }
  switch (input.base) {
    case 'limit':
      return sats(coin) <= input.limitSats;
    case 'all':
      return true;
    case 'none':
      return false;
  }
}
