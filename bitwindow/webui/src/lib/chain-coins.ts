import type { ChainCoin, CoinKind, CoinOrigin, WalletTx } from '@/lib/wallet/types';

type Json = Record<string, unknown>;

const isObject = (value: unknown): value is Json => typeof value === 'object' && value !== null && !Array.isArray(value);
const sats = (value: unknown): bigint => (typeof value === 'number' ? BigInt(Math.trunc(value)) : 0n);

function outpointOf(json: unknown): { outpoint: string; origin: CoinOrigin } {
  if (!isObject(json)) {
    throw new Error('an outpoint is not an object');
  }
  const { Regular, Coinbase, Payout, UnsuccessfulWithdrawal, Deposit } = json;
  if (isObject(Regular)) {
    return { outpoint: `${Regular.txid}:${Regular.vout}`, origin: 'regular' };
  }
  if (isObject(Coinbase)) {
    return { outpoint: `${Coinbase.txid ?? Coinbase.merkle_root}:${Coinbase.vout}`, origin: 'coinbase' };
  }
  if (isObject(Payout)) {
    return { outpoint: `${Payout.hash}:${Payout.vout}`, origin: 'payout' };
  }
  if (isObject(UnsuccessfulWithdrawal)) {
    return { outpoint: `${UnsuccessfulWithdrawal.m6id}:${UnsuccessfulWithdrawal.vout}`, origin: 'returned' };
  }
  if (typeof Deposit === 'string') {
    return { outpoint: Deposit, origin: 'deposit' };
  }
  throw new Error(`unknown outpoint kind: ${Object.keys(json).join(', ')}`);
}

function contentOf(content: Json): { kind: CoinKind; valueSats: bigint } {
  if (content.Value !== undefined) {
    return { kind: 'value', valueSats: sats(content.Value) };
  }
  const { Withdrawal, SwapOffer, SwapReserved, SwapProven } = content;
  if (isObject(Withdrawal)) {
    return {
      kind: 'withdrawal',
      valueSats: sats(Withdrawal.value_sats ?? Withdrawal.value) + sats(Withdrawal.main_fee_sats ?? Withdrawal.main_fee),
    };
  }
  if (isObject(SwapOffer)) {
    return { kind: 'swapOffer', valueSats: sats(SwapOffer.escrow_sats) };
  }
  if (isObject(SwapReserved)) {
    const bond = isObject(SwapReserved.terms) ? sats(SwapReserved.terms.bond_sats) : 0n;
    return { kind: 'swapReserved', valueSats: sats(SwapReserved.escrow_sats) + bond };
  }
  if (isObject(SwapProven)) {
    return { kind: 'swapProven', valueSats: sats(SwapProven.amount_sats) };
  }
  return { kind: 'unknown', valueSats: 0n };
}

/** The coins in a Thunder node's get_wallet_utxos JSON. */
export function parseThunderCoins(utxosJson: string): ChainCoin[] {
  const list: unknown = JSON.parse(utxosJson || '[]');
  if (!Array.isArray(list)) {
    throw new Error('the wallet UTXOs are not a list');
  }
  return list.map((item) => {
    if (!isObject(item) || !isObject(item.output) || !isObject(item.output.content)) {
      throw new Error('an entry is not an {outpoint, output} pair');
    }
    const { kind, valueSats } = contentOf(item.output.content);
    return {
      ...outpointOf(item.outpoint),
      address: String(item.output.address ?? ''),
      valueSats,
      kind,
      confirmed: item.confirmed !== false,
      spendable: (kind === 'value' || kind === 'withdrawal') && item.spendable !== false,
    };
  });
}

/** The transactions that the wallet sent, or null when the chain lists none. */
export function sentTxids(transactions: WalletTx[]): Set<string> | null {
  return transactions.length === 0 ? null : new Set(transactions.filter((t) => t.amountSats < 0n).map((t) => t.txid));
}

/** What the coin is. The first output of a sent transaction is the payment. */
export function coinTitle(coin: ChainCoin, sent: Set<string> | null, l1Name: string): string {
  if (coin.kind === 'unknown') {
    return 'Other Output';
  }
  if (coin.kind === 'swapOffer' || coin.kind === 'swapReserved' || coin.kind === 'swapProven') {
    return 'Swap';
  }
  switch (coin.origin) {
    case 'deposit':
      return `Deposit from ${l1Name}`;
    case 'coinbase':
      return 'Block Reward';
    case 'returned':
      return 'Withdrawal Returned';
    case 'payout':
      return 'Payout';
    case 'regular':
      if (coin.kind === 'withdrawal') {
        return 'Withdrawal';
      }
      if (sent === null) {
        return 'Coin';
      }
      return sent.has(coin.outpoint.split(':')[0]) && !coin.outpoint.endsWith(':0') ? 'Change' : 'Received';
  }
}

/** The state of the coin, or null for a confirmed coin the wallet can spend. */
export function coinState(coin: ChainCoin): string | null {
  if (!coin.confirmed) {
    return 'Unconfirmed';
  }
  if (coin.kind === 'withdrawal') {
    return 'In a Withdrawal';
  }
  return !coin.spendable && coin.kind === 'value' ? 'Maturing' : null;
}

/** The sats the coin shows, or null for an output that holds no amount. */
export function coinSats(coin: ChainCoin): bigint | null {
  return coin.kind === 'unknown' ? null : coin.valueSats;
}

export type CoinSort = 'amount' | 'type' | 'output' | 'address';
export const coinSorts: CoinSort[] = ['amount', 'type', 'output', 'address'];

const text = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);
const big = (a: bigint, b: bigint) => (a < b ? -1 : a > b ? 1 : 0);

/** The coins in sort order, the largest first by default. */
export function sortCoins(
  coins: ChainCoin[],
  title: (coin: ChainCoin) => string,
  sort: CoinSort = 'amount',
  ascending = false,
): ChainCoin[] {
  const order = (a: ChainCoin, b: ChainCoin): number => {
    switch (sort) {
      case 'amount':
        return big(coinSats(a) ?? 0n, coinSats(b) ?? 0n) || big(a.valueSats, b.valueSats);
      case 'type':
        return text(title(a), title(b));
      case 'output':
        return text(a.outpoint, b.outpoint);
      case 'address':
        return text(a.address, b.address);
    }
  };
  return [...coins].sort((a, b) => (ascending ? order(a, b) : order(b, a)));
}
