'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { FieldRow } from '@/components/modern/field';
import type { ModernIconName } from '@/components/modern/icon';
import { Panel } from '@/components/modern/page';
import { Button, CardError, ChoiceRow, Empty, FormError, GroupTitle, Link, shortOutput } from '@/components/modern/parts';
import { CoinSelectionStrategy, WalletService } from '@/gen/wallet/v1/wallet_pb';
import type { UnspentOutput } from '@/gen/walletmanager/v1/walletmanager_pb';
import { strategies, strategyKey, strategyOf } from '@/lib/coin-selection';
import { formatDateTime, formatDay } from '@/lib/format';
import { useBitwindowdClient } from '@/lib/rpc';
import { useMoney } from '@/lib/unit';
import { utxoKey, utxoMatchesSearch, utxoTime } from '@/lib/utxos';

const page = 50;

const strategyIcons: Record<CoinSelectionStrategy, ModernIconName> = {
  [CoinSelectionStrategy.UNSPECIFIED]: 'arrowDown',
  [CoinSelectionStrategy.LARGEST_FIRST]: 'arrowDown',
  [CoinSelectionStrategy.SMALLEST_FIRST]: 'arrowUp',
  [CoinSelectionStrategy.RANDOM]: 'shuffle',
  [CoinSelectionStrategy.BRANCH_AND_BOUND]: 'split',
};

/** "Largest first": the name of a strategy with the first word capital only. */
function subtitleName(name: string): string {
  const [first, ...rest] = name.split(' ');
  return [first, ...rest.map((w) => w.toLowerCase())].join(' ');
}

/** The coins that pay, and how the wallet selects them. */
export function PayFromPanel({
  coins,
  coinsError,
  selected,
  strategy,
  labelOf,
  sendError,
  onSelect,
  onBack,
  onClose,
}: {
  /** The free coins of the wallet. */
  coins: UnspentOutput[];
  coinsError: string | null;
  selected: UnspentOutput[];
  strategy: CoinSelectionStrategy;
  labelOf: (coin: UnspentOutput) => string;
  sendError: string | null;
  onSelect: (keys: string[]) => void;
  onBack: () => void;
  onClose: () => void;
}) {
  const wallet = useBitwindowdClient(WalletService);
  const queryClient = useQueryClient();
  const [query, setQuery] = useState('');
  const [shown, setShown] = useState(page);
  const [error, setError] = useState<string | null>(null);
  const picked = new Set(selected.map(utxoKey));
  const needle = query.trim().toLowerCase();
  const money = useMoney();
  const amount = (coin: UnspentOutput) => money.coin(coin.amountSats);
  const found = coins.filter((coin) => {
    const time = utxoTime(coin);
    return (
      !needle ||
      utxoMatchesSearch(coin, needle, labelOf(coin)) ||
      amount(coin).toLowerCase().includes(needle) ||
      (time !== null && formatDateTime(time).toLowerCase().includes(needle))
    );
  });

  const setStrategy = async (value: CoinSelectionStrategy) => {
    setError(null);
    try {
      await wallet.setCoinSelectionStrategy({ strategy: value });
      await queryClient.invalidateQueries({ queryKey: strategyKey });
    } catch (err) {
      setError(`Could not save the coin selection: ${errorText(err)}`);
    }
  };
  const toggle = (key: string) =>
    onSelect(picked.has(key) ? [...picked].filter((k) => k !== key) : [...picked, key]);

  return (
    <Panel
      title="Pay From"
      onBack={onBack}
      onClose={onClose}
      footer={
        <>
          <FormError error={error ?? sendError} />
          <Button label="Done" onClick={onBack} />
        </>
      }
    >
      <ChoiceRow
        icon="coins"
        title="Any UTXO"
        subtitle={subtitleName(strategyOf(strategy).name)}
        selected={picked.size === 0}
        onClick={() => onSelect([])}
      />
      <GroupTitle>Coin Selection</GroupTitle>
      {strategies.map((s) => (
        <ChoiceRow
          key={s.value}
          icon={strategyIcons[s.value]}
          title={s.name}
          subtitle={s.description}
          selected={s.value === strategyOf(strategy).value}
          onClick={() => void setStrategy(s.value)}
        />
      ))}
      <GroupTitle>UTXOs</GroupTitle>
      {coinsError ? <CardError error={coinsError} /> : coins.length === 0 && <Empty>No free UTXOs</Empty>}
      {coins.length > 0 && (
        <FieldRow
          icon="search"
          label="Search UTXOs"
          placeholder="Amount, address or label"
          value={query}
          onChange={(text) => {
            setQuery(text);
            setShown(page);
          }}
          trailing={<span />}
        />
      )}
      {coins.length > 0 && found.length === 0 && <Empty>No UTXO matches</Empty>}
      {found.slice(0, shown).map((coin) => {
        const key = utxoKey(coin);
        const time = utxoTime(coin);
        return (
          <ChoiceRow
            key={key}
            icon="coins"
            title={amount(coin)}
            subtitle={[labelOf(coin), shortOutput(key), time ? formatDay(time) : ''].filter(Boolean).join(' · ')}
            selected={picked.has(key)}
            onClick={() => toggle(key)}
          />
        );
      })}
      {found.length > shown && (
        <div className="flex justify-center">
          <Link label="Show More" onClick={() => setShown(shown + page)} />
        </div>
      )}
    </Panel>
  );
}
