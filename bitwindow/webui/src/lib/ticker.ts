export type Ticker = { name: string; symbol: string; subunit: string; subunitSingular: string };

export const bitcoin: Ticker = { name: 'Bitcoin', symbol: 'BTC', subunit: 'sats', subunitSingular: 'sat' };
export const ecash: Ticker = { name: 'eCash', symbol: 'ECX', subunit: 'szats', subunitSingular: 'szat' };

export function tickerForNetwork(network: string): Ticker {
  return network === 'mainnet' || network === 'bitcoin' ? bitcoin : ecash;
}
