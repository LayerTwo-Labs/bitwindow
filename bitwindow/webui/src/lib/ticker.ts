export type Ticker = {
  name: string;
  symbol: string;
  subunit: string;
  subunitSingular: string;
  /** The subunit in title case, for a menu. */
  subunitLabel: string;
};

export const bitcoin: Ticker = { name: 'Bitcoin', symbol: 'BTC', subunit: 'sats', subunitSingular: 'sat', subunitLabel: 'Satoshis' };
export const ecash: Ticker = { name: 'eCash', symbol: 'ECX', subunit: 'szats', subunitSingular: 'szat', subunitLabel: 'Szats' };

export function tickerForNetwork(network: string): Ticker {
  return network === 'mainnet' || network === 'bitcoin' ? bitcoin : ecash;
}
