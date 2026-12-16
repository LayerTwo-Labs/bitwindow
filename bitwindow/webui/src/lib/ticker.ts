export type Ticker = { symbol: string; subunit: string; subunitSingular: string };

export const bitcoin: Ticker = { symbol: 'BTC', subunit: 'sats', subunitSingular: 'sat' };
export const ecash: Ticker = { symbol: 'ECX', subunit: 'szats', subunitSingular: 'szat' };

export function tickerForNetwork(network: string): Ticker {
  return network === 'mainnet' || network === 'bitcoin' ? bitcoin : ecash;
}
