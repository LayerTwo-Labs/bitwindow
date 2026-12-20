'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { type Column, DataTable } from '@/components/data-table';
import { errorText } from '@/components/l1-overview';
import { ImportKeyDialog } from '@/components/truthcoin-import-key';
import { ListMessage, PageHead } from '@/components/truthcoin-parts';
import { Card, InlineError, StatusCell } from '@/components/ui';
import { formatCoin, formatSubunits, shortAddress } from '@/lib/format';
import { type AddressPosition, formatChance, formatCount, type Market, maxPayoutSats, stateNames, truthcoinPath } from '@/lib/truthcoin';
import { truthcoinKey, useMarketDetails, useMarkets, usePositions, useWalletAddresses } from '@/lib/truthcoin-queries';

const sats = (value: number) => formatSubunits(value, 'sats');
const positionId = (h: AddressPosition) => `${h.address}-${h.position.marketId}-${h.position.outcomeIndex}`;

/** The share positions of every wallet address, and the markets the wallet created. */
export function Portfolio() {
  const router = useRouter();
  const queryClient = useQueryClient();
  const [importing, setImporting] = useState(false);
  const addresses = useWalletAddresses();
  const positions = usePositions(addresses.data);
  const markets = useMarkets();
  const { details, error: detailError } = useMarketDetails((markets.data ?? []).map((m) => m.marketId));
  const refresh = () => void queryClient.invalidateQueries({ queryKey: truthcoinKey() });
  const openMarket = (id: string, outcome?: number) => router.push(truthcoinPath('markets', { id, outcome }));
  const wallet = addresses.data ?? [];
  const held = [...(positions.data?.positions ?? [])].sort((a, b) => b.position.currentValue - a.position.currentValue);
  const activeMarkets = new Set(held.map((h) => h.position.marketId)).size;
  const yours = (markets.data ?? []).flatMap((m) => {
    const detail = details.get(m.marketId);
    return detail && wallet.includes(detail.marketMaker) ? [detail] : [];
  });
  const loadError = addresses.error
    ? `Failed to read the wallet addresses: ${errorText(addresses.error)}`
    : positions.error
      ? `Failed to load the positions: ${errorText(positions.error)}`
      : null;
  const marketsError = markets.error ?? detailError;
  const titleOf = (id: string) => details.get(id)?.title ?? markets.data?.find((m) => m.marketId === id)?.title ?? id;
  const outcomeOf = (h: AddressPosition) =>
    details.get(h.position.marketId)?.outcomes.find((o) => o.index === h.position.outcomeIndex)?.label ?? h.position.outcomeName;

  const positionColumns: Column<AddressPosition>[] = [
    { key: 'market', label: 'Market', width: 'minmax(200px,2fr)', cell: (h) => <span className="truncate">{titleOf(h.position.marketId)}</span> },
    { key: 'outcome', label: 'Outcome', width: 'minmax(100px,1fr)', cell: (h) => <span className="truncate">{outcomeOf(h)}</span> },
    { key: 'shares', label: 'Shares', width: '90px', right: true, cell: (h) => formatCount(h.position.shares) },
    { key: 'price', label: 'Price', width: '70px', right: true, cell: (h) => formatChance(h.position.currentPrice) },
    { key: 'value', label: 'Value', width: '120px', right: true, cell: (h) => sats(Math.round(h.position.currentValue)) },
    { key: 'pays', label: 'Pays if it wins', width: '130px', right: true, cell: (h) => sats(h.position.shares) },
    { key: 'address', label: 'Address', width: '130px', cell: (h) => <span className="font-mono">{shortAddress(h.address, 6, 4)}</span> },
  ];
  const marketColumns: Column<Market>[] = [
    { key: 'market', label: 'Market', width: 'minmax(180px,2fr)', cell: (m) => <span className="truncate">{m.title}</span> },
    {
      key: 'state',
      label: 'State',
      width: '100px',
      cell: (m) => <StatusCell tone={m.state === 'trading' ? 'success' : 'neutral'} label={stateNames[m.state]} />,
    },
    { key: 'volume', label: 'Volume', width: '120px', right: true, cell: (m) => sats(m.totalVolumeSats) },
    { key: 'liquidity', label: 'Liquidity', width: '130px', right: true, cell: (m) => formatCoin(m.liquiditySats) },
  ];

  let positionsBody: React.ReactNode;
  if (loadError) {
    positionsBody = <ListMessage message={loadError} action="Try again" onAction={refresh} />;
  } else if (addresses.isPending || positions.isPending) {
    positionsBody = <ListMessage message="Positions load" />;
  } else if (held.length === 0) {
    positionsBody = <ListMessage message="You hold no share yet" action="Open the markets" onAction={() => router.push(truthcoinPath('markets'))} />;
  } else {
    positionsBody = (
      <Card className="flex min-h-[240px] flex-col overflow-hidden">
        <h2 className="px-4 pt-4 pb-2 text-[15px] font-semibold">Open positions</h2>
        <DataTable
          label="Open positions"
          columns={positionColumns}
          rows={held}
          rowId={positionId}
          empty="You hold no share yet"
          onSelect={(h) => openMarket(h.position.marketId, h.position.outcomeIndex)}
          menu={(h) => [{ label: 'Trade', onSelect: () => openMarket(h.position.marketId, h.position.outcomeIndex) }]}
        />
      </Card>
    );
  }
  const failed = loadError !== null;

  return (
    <>
      <PageHead
        title="Portfolio"
        subtitle={wallet.length === 0 ? 'No wallet address yet' : `${shortAddress(wallet[0], 8, 4)} · ${wallet.length} addresses`}
        stats={[
          { label: 'Portfolio value', value: sats(failed ? 0 : (positions.data?.totalValue ?? 0)), caption: 'value of every open share' },
          { label: 'Open positions', value: `${failed ? 0 : held.length}`, caption: `across ${failed ? 0 : activeMarkets} markets` },
          { label: 'Pays at most', value: sats(failed ? 0 : maxPayoutSats(held)), caption: 'if your best outcome wins in each market' },
          { label: 'Your markets', value: `${yours.length}`, caption: 'markets that you created' },
        ]}
        menu={[
          { label: 'Refresh', onSelect: refresh },
          { label: 'Markets', onSelect: () => router.push(truthcoinPath('markets')) },
          { label: 'Import private key', onSelect: () => setImporting(true) },
        ]}
      />
      <div className="flex min-h-0 flex-col gap-3 lg:flex-row">
        <div className="flex min-w-0 flex-col lg:flex-[3]">{positionsBody}</div>
        <Card className="flex min-h-[200px] min-w-0 flex-col overflow-hidden lg:flex-[2]">
          <div className="flex flex-col gap-0.5 px-4 pt-4 pb-2">
            <h2 className="text-[15px] font-semibold">Your markets</h2>
            <p className="text-[12px] text-ink-2">Markets that you created.</p>
            <InlineError>{marketsError ? errorText(marketsError) : null}</InlineError>
          </div>
          <DataTable
            label="Your markets"
            columns={marketColumns}
            rows={yours}
            rowId={(m) => m.marketId}
            empty="You created no market yet"
            onSelect={(m) => openMarket(m.marketId)}
            menu={(m) => [{ label: 'Open', onSelect: () => openMarket(m.marketId) }]}
          />
        </Card>
      </div>
      {importing && <ImportKeyDialog onClose={() => setImporting(false)} />}
    </>
  );
}
