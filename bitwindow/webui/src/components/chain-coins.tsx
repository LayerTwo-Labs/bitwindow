'use client';

import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { useCopy } from '@/components/modern/copy';
import { Panel } from '@/components/modern/page';
import {
  Address,
  Amount,
  Button,
  Card,
  CardError,
  Empty,
  GroupTitle,
  Link,
  Row,
  SectionHead,
  shortOutput,
  Spinner,
  ValueRow,
} from '@/components/modern/parts';
import { useMoney } from '@/components/news-parts';
import { type CoinSort, coinSats, coinSorts, coinState, coinTitle, sentTxids, sortCoins } from '@/lib/chain-coins';
import { formatCoin, groupThousands } from '@/lib/format';
import type { ChainCoin, ChainId } from '@/lib/wallet';
import { useWalletCoins, useWalletTransactions } from '@/lib/wallet-hooks';

const cardRows = 5;

export type ChainCoins = {
  /** The largest first. Null while the wallet reads them. */
  coins: ChainCoin[] | null;
  error: string | null;
  title: (coin: ChainCoin) => string;
};

/** The coins of the wallet on chain, with what each coin is. */
export function useChainCoins(chain: Exclude<ChainId, 'l1'>): ChainCoins {
  const { ticker } = useMoney();
  const coins = useWalletCoins(chain);
  const txs = useWalletTransactions(chain);
  const sent = sentTxids(txs.data ?? []);
  const title = (coin: ChainCoin) => coinTitle(coin, sent, ticker.name);
  const error = coins.error ?? txs.error;
  return {
    coins: coins.data ? sortCoins(coins.data, title) : null,
    error: error ? errorText(error) : null,
    title,
  };
}

/** The amount of coin and its unit, in the unit of the app. Empty for an output with no amount. */
function useCoinAmount(): (coin: ChainCoin) => { value: string; unit: string } {
  const { ticker, unit } = useMoney();
  return (coin) => {
    const sats = coinSats(coin);
    if (sats === null) {
      return { value: '', unit: '' };
    }
    return unit === 'coin'
      ? { value: formatCoin(sats), unit: ticker.symbol }
      : { value: groupThousands(sats), unit: ticker.subunit };
  };
}

function CoinRow({ coin, title, onOpen }: { coin: ChainCoin; title: string; onOpen: () => void }) {
  const amount = useCoinAmount()(coin);
  return (
    <Row
      icon="coins"
      accent={!coin.confirmed}
      title={title}
      subtitle={[shortOutput(coin.outpoint), coinState(coin)].filter(Boolean).join(' · ')}
      trailing={<Amount value={amount.value} detail={amount.unit} />}
      onClick={onOpen}
    />
  );
}

/** The largest coins of the sidechain wallet. */
export function YourUtxosCard({
  coins,
  onSeeAll,
  onOpen,
}: {
  coins: ChainCoins;
  onSeeAll: () => void;
  onOpen: (coin: ChainCoin) => void;
}) {
  const list = coins.coins ?? [];
  return (
    <Card>
      <SectionHead title="Your UTXOs" size={18} actions={list.length > 0 && <Link label="See All ›" onClick={onSeeAll} />} />
      <div className="h-1" />
      <CardError error={coins.error} />
      {coins.coins === null && coins.error === null ? (
        <div className="flex justify-center py-6">
          <Spinner />
        </div>
      ) : list.length === 0 ? (
        !coins.error && <Empty>No UTXOs yet</Empty>
      ) : (
        list
          .slice(0, cardRows)
          .map((c) => <CoinRow key={c.outpoint} coin={c} title={coins.title(c)} onOpen={() => onOpen(c)} />)
      )}
    </Card>
  );
}

/** Every coin of the sidechain wallet, in the order the user picks. */
export function UtxosPanel({
  coins,
  onOpen,
  onClose,
}: {
  coins: ChainCoins;
  onOpen: (coin: ChainCoin) => void;
  onClose: () => void;
}) {
  const [sort, setSort] = useState<{ by: CoinSort; ascending: boolean }>({ by: 'amount', ascending: false });
  const shown = sortCoins(coins.coins ?? [], coins.title, sort.by, sort.ascending);
  return (
    <Panel
      title="Your UTXOs"
      onClose={onClose}
      menu={coinSorts.map((by) => ({
        label: by === sort.by ? `Sort by ${by} ${sort.ascending ? '↑' : '↓'}` : `Sort by ${by}`,
        checked: by === sort.by,
        onSelect: () => setSort({ by, ascending: by !== sort.by || !sort.ascending }),
      }))}
    >
      <CardError error={coins.error} />
      {shown.map((c) => (
        <CoinRow key={c.outpoint} coin={c} title={coins.title(c)} onOpen={() => onOpen(c)} />
      ))}
    </Panel>
  );
}

/** The details of one coin. A coin that left the wallet keeps its last details. */
export function UtxoPanel({
  coin,
  coins,
  onBack,
  onClose,
}: {
  coin: ChainCoin;
  coins: ChainCoins;
  onBack?: () => void;
  onClose: () => void;
}) {
  const { copy, error } = useCopy();
  const amount = useCoinAmount()(coin);
  const spent = coins.coins !== null && !coins.coins.some((c) => c.outpoint === coin.outpoint);
  const status = !spent ? (coinState(coin) ?? 'Confirmed') : coin.confirmed ? 'Spent' : 'No Longer in This Wallet';
  return (
    <Panel
      title={coins.title(coin)}
      onClose={onClose}
      onBack={onBack}
      footer={<Button label="Copy Output" onClick={() => copy(coin.outpoint)} />}
    >
      <div className="h-2" />
      {amount.value !== '' && (
        <div className="pb-5 text-center text-[40px] leading-[1.25] font-medium break-words">{`${amount.value} ${amount.unit}`}</div>
      )}
      <ValueRow label="Status" value={status} />
      <ValueRow label="Output" value={shortOutput(coin.outpoint)} title={coin.outpoint} onClick={() => copy(coin.outpoint)} />
      {coin.address !== '' && (
        <>
          <GroupTitle>Address</GroupTitle>
          <button type="button" className="text-left" onClick={() => copy(coin.address)}>
            <Address address={coin.address} />
          </button>
        </>
      )}
      <CardError error={error} />
    </Panel>
  );
}
