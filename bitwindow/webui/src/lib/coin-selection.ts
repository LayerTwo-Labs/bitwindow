'use client';

import { useQuery } from '@tanstack/react-query';
import { CoinSelectionStrategy, WalletService } from '@/gen/wallet/v1/wallet_pb';
import { CoinOrder, type UnspentOutput } from '@/gen/walletmanager/v1/walletmanager_pb';
import { formatCoin, formatDateTime } from '@/lib/format';
import { useBitwindowdClient } from '@/lib/rpc';
import { utxoTime } from '@/lib/utxos';

export const strategyKey = ['coinSelectionStrategy'];

export const strategies: { value: CoinSelectionStrategy; name: string; description: string; order: CoinOrder }[] = [
  {
    value: CoinSelectionStrategy.LARGEST_FIRST,
    name: 'Largest First',
    description: 'Minimizes number of inputs for lower fees now',
    order: CoinOrder.LARGEST_FIRST,
  },
  {
    value: CoinSelectionStrategy.SMALLEST_FIRST,
    name: 'Smallest First',
    description: 'Cleans up small UTXOs over time',
    order: CoinOrder.SMALLEST_FIRST,
  },
  {
    value: CoinSelectionStrategy.RANDOM,
    name: 'Random',
    description: 'Better privacy, harder to fingerprint',
    order: CoinOrder.RANDOM,
  },
  {
    value: CoinSelectionStrategy.BRANCH_AND_BOUND,
    name: 'Branch and Bound',
    description: 'Finds an exact match to avoid a change output',
    order: CoinOrder.BRANCH_AND_BOUND,
  },
];

/** The strategy of a stored value. An unset value is Largest First. */
export function strategyOf(value: CoinSelectionStrategy): (typeof strategies)[number] {
  return strategies.find((s) => s.value === value) ?? strategies[0];
}

/** The coins a send pins: the picked coins, else the coins of the preview of the same form. */
export function sendInputs(picked: UnspentOutput[], previewInputs: UnspentOutput[] | undefined): UnspentOutput[] {
  return picked.length > 0 ? picked : (previewInputs ?? []);
}

/** A coin as the coin picker lists it: "a1b2c3..:1 (0.5 BTC) received <time>". */
export function coinPickText(utxo: UnspentOutput, unit: string, long = true): string {
  const time = utxoTime(utxo);
  const received = long && time ? ` received ${formatDateTime(time)}` : '';
  return `${utxo.txid.slice(0, 6)}..:${utxo.vout} (${formatCoin(utxo.amountSats, unit)})${received}`;
}

/** The stored coin selection strategy. */
export function useCoinSelectionStrategy() {
  const wallet = useBitwindowdClient(WalletService);
  return useQuery({
    queryKey: strategyKey,
    queryFn: async () => strategyOf((await wallet.getCoinSelectionStrategy({})).strategy),
  });
}
