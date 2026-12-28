import type { Timestamp } from '@bufbuild/protobuf/wkt';
import type { Cheque, PreviewSweepResponse } from '@/gen/wallet/v1/wallet_pb';
import { formatDay, formatTime, parseCoin } from '@/lib/format';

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

/** True for a check that is not swept and holds less than its amount. */
export function needsFunds(check: Cheque): boolean {
  return !isSwept(check) && !check.funded;
}

/** The status of a check in the Modern look. */
export function checkStatus(check: Cheque): 'Swept' | 'Funded' | 'Partly funded' | 'Unfunded' {
  if (isSwept(check)) {
    return 'Swept';
  }
  return check.funded ? 'Funded' : check.fundedTxids.length > 0 ? 'Partly funded' : 'Unfunded';
}

/** The day the check was made, such as "12 Dec", or null for an unset time. */
export function checkDay(check: Cheque): string | null {
  const time = check.createdAt;
  return !time || time.seconds === 0n ? null : formatDay(new Date(Number(time.seconds) * 1000));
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
