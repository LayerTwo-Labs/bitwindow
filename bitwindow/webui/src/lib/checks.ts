import type { Timestamp } from '@bufbuild/protobuf/wkt';
import type { Cheque, PreviewSweepResponse } from '@/gen/wallet/v1/wallet_pb';
import { formatTime, parseCoin } from '@/lib/format';
import type { Tone } from '@/lib/l1';

export const checksPath = '/checks';
export const writeCheckPath = `${checksPath}?create=1`;

export const minCheckSats = 546n;
const maxCheckSats = 21_000_000n * 100_000_000n;

/** The confirmation target, in blocks, of a payment to a check. */
export const checkFundFeeTarget = 6;

/** Sweep txid the server stores for a check cashed outside this wallet. */
export const sweptOutsideTxid = 'swept_externally';

/** The sats of a typed check amount, or the error text. */
export function checkAmount(text: string): { sats: bigint } | { error: string } {
  const trimmed = text.trim();
  if (trimmed === '') {
    return { error: 'Please enter an amount' };
  }
  const sats = parseCoin(trimmed);
  if (sats === null || sats < minCheckSats || sats > maxCheckSats) {
    return { error: 'Please enter a valid amount' };
  }
  return { sats };
}

export function isSwept(check: Cheque): boolean {
  return (check.sweptTxid ?? '') !== '';
}

export function awaitsFunding(check: Cheque): boolean {
  return !isSwept(check) && check.fundedTxids.length === 0;
}

export function isPartlyFunded(check: Cheque): boolean {
  return !isSwept(check) && check.fundedTxids.length > 0 && !check.funded;
}

export function holdsCoins(check: Cheque): boolean {
  return !isSwept(check) && check.onCheckSats > 0n;
}

export function checkStatusLabel(check: Cheque): string {
  if (isSwept(check)) {
    return 'Swept';
  }
  return check.funded ? 'Funded' : check.fundedTxids.length > 0 ? 'Partially Funded' : 'Awaiting funding';
}

/** The status in the checks table, where a check with no coins yet is "Unfunded". */
export function checkTableStatus(check: Cheque): string {
  const label = checkStatusLabel(check);
  return label === 'Awaiting funding' ? 'Unfunded' : label;
}

export function checkStatusTone(check: Cheque): Tone {
  if (isSwept(check)) {
    return 'neutral';
  }
  return check.funded ? 'success' : 'warning';
}

/** The sats the check address still needs to hold the check amount. */
export function checkMissingSats(check: Cheque): bigint {
  const missing = check.expectedAmountSats - (check.actualAmountSats ?? 0n);
  return missing > 0n ? missing : 0n;
}

/** "18 Dec 14:05", or "-" for an unset time. */
export function formatCheckDate(time: Timestamp | undefined): string {
  if (!time || (time.seconds === 0n && time.nanos === 0)) {
    return '-';
  }
  return formatTime(new Date(Number(time.seconds) * 1000 + Math.floor(time.nanos / 1_000_000)));
}

/** "a1b2c3d4e5…f6a7b8c". */
export function shortSweepTxid(txid: string): string {
  return `${txid.slice(0, 10)}…${txid.slice(-7)}`;
}

/** "a1b2c3d4e5...f6a7b8c9d0". */
export function shortCashedTxid(txid: string): string {
  return `${txid.slice(0, 10)}...${txid.slice(-10)}`;
}

/** Why a key cannot be swept, or null. */
export function sweepProblem(preview: PreviewSweepResponse): string | null {
  if (preview.amountSats === 0n) {
    return 'This key holds no coins.';
  }
  const reason = preview.invalidReason;
  return reason === '' ? null : `${reason[0].toUpperCase()}${reason.slice(1)}.`;
}

/** Why the wallet cannot pay the sats a check still needs, or null. */
export function fundProblem(missing: bigint): string | null {
  if (missing <= 0n) {
    return 'the check is already funded';
  }
  if (missing < minCheckSats) {
    return `the check needs ${missing} sats, less than the ${minCheckSats} sat minimum of a payment`;
  }
  return null;
}

/** The explorer host that the network list gives, else the host that BitWindow uses for the network slot. */
function explorerHost(network: string, host: string): string {
  if (host !== '') {
    return host;
  }
  switch (network) {
    case 'mainnet':
      return 'mempool.space';
    case 'testnet':
      return 'explorer.testnet.drivechain.info';
    default:
      return 'explorer.signet.drivechain.info';
  }
}

/** The explorer page of an address on the network that drivechaind runs. */
export function explorerAddressUrl(address: string, network: string, host: string): string {
  return `https://${explorerHost(network, host)}/address/${address}`;
}

/** The explorer page of a transaction on the network that drivechaind runs. */
export function explorerTxUrl(txid: string, network: string, host: string): string {
  return `https://${explorerHost(network, host)}/tx/${txid}`;
}

/** The explorer page of a block on the network that drivechaind runs. */
export function explorerBlockUrl(hash: string, network: string, host: string): string {
  return `https://${explorerHost(network, host)}/block/${hash}`;
}

/** Runs each task after the task before it ends. */
export function serialQueue(): <T>(task: () => Promise<T>) => Promise<T> {
  let tail: Promise<unknown> = Promise.resolve();
  return <T>(task: () => Promise<T>) => {
    const run = tail.then(task, task);
    tail = run.catch(() => undefined);
    return run;
  };
}
