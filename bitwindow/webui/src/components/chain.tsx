'use client';

import { Code, ConnectError } from '@connectrpc/connect';
import { useQueries, useQuery, useQueryClient } from '@tanstack/react-query';
import { useRouter, useSearchParams } from 'next/navigation';
import { useMemo, useState } from 'react';
import { AllChainsCard } from '@/components/all-chains';
import { useChainCoins, UtxoPanel, UtxosPanel, YourUtxosCard } from '@/components/chain-coins';
import { ReceivePanel, SendPanel } from '@/components/chain-transfer';
import { DrivechainActivitySection, DrivechainEventReceipt } from '@/components/drivechain-events';
import { errorText } from '@/components/l1-overview';
import { Hero } from '@/components/modern/hero';
import { Columns, Panel } from '@/components/modern/page';
import {
  Action,
  ActionRow,
  Amount,
  Card,
  CardError,
  Empty,
  GroupTitle,
  Row,
  SectionHead,
  SkeletonRows,
  Link as TextLink,
  ValueRow,
} from '@/components/modern/parts';
import { Receipt } from '@/components/modern/receipt';
import { OtherUnit } from '@/components/modern/unit';
import { useMoney } from '@/components/news-parts';
import { MovePanel } from '@/components/sidechain-move';
import { Channels } from '@/components/truthcoin-channels';
import { MarketCreate } from '@/components/truthcoin-create';
import { MarketDetail } from '@/components/truthcoin-market';
import { MarketExplorer } from '@/components/truthcoin-markets';
import { TruthcoinMore, useTruthcoinOpen } from '@/components/truthcoin-more';
import { VoteSimulator } from '@/components/truthcoin-simulator';
import { Portfolio } from '@/components/truthcoin-portfolio';
import { Voting } from '@/components/truthcoin-voting';
import { copyText } from '@/components/ui';
import type { DrivechainEvent } from '@/gen/drivechain/v1/drivechain_pb';
import type { ChainCoin } from '@/lib/wallet';
import { ExplorerService } from '@/gen/explorer/v1/explorer_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { type ChainApi, type ChainWalletTx, useChainApi } from '@/lib/chain-api';
import {
  type ChainEntry,
  chainEntries,
  chainEntryDetail,
  chainEntryIcon,
  chainEntryPending,
  chainEntryTitle,
  chainReceiptSteps,
  chainReceiptTitle,
  firstChainEntries,
  groupChainEntries,
  ownFeeSats,
  paidSats,
} from '@/lib/chain-home';
import { chainHexColor } from '@/lib/drivechain-events';
import { formatCoin, formatSignedCoin, formatSubunits, shortId } from '@/lib/format';
import { drivechainPath } from '@/lib/nav';
import { keys, useBinaries, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { binaryTypeOf, chainTitle, parsePendingBundle } from '@/lib/sidechains';
import type { Ticker } from '@/lib/ticker';
import { parseTruthcoinTab, type TruthcoinTab, truthcoinPath } from '@/lib/truthcoin';
import { useReceiveAddress, useWalletBalance, useWalletSend } from '@/lib/wallet-hooks';

type Open =
  | { kind: 'send' }
  | { kind: 'receive' }
  | { kind: 'move' }
  | { kind: 'activity' }
  | { kind: 'entry'; txid: string; back: boolean }
  | { kind: 'event'; event: DrivechainEvent }
  | { kind: 'coins' }
  | { kind: 'coin'; coin: ChainCoin; back: boolean }
  | null;

function useChain(name: string, api: ChainApi | null, walletId: string, slot: number | null, nodeBalance: boolean) {
  const orchestrator = useClient(OrchestratorService);
  const explorer = useClient(ExplorerService);
  const wallet = useClient(WalletManagerService);
  const type = binaryTypeOf(name);
  const key = keys.chain(name);
  const balance = useQuery({
    queryKey: [...key, 'balance'],
    queryFn: () => orchestrator.getSidechainBalance({ sidechain: type ?? undefined }),
    enabled: type !== null && nodeBalance,
  });
  const overview = useQuery({ queryKey: [...key, 'overview'], queryFn: () => explorer.getOverview({ chain: name }) });
  const bundle = useQuery({
    queryKey: [...key, 'bundle'],
    queryFn: async () => parsePendingBundle(api?.pendingBundleJson ? await api.pendingBundleJson() : ''),
    enabled: api !== null,
  });
  const txs = useQuery({
    queryKey: [...key, 'txs'],
    queryFn: async () => (api?.walletTransactions ? await api.walletTransactions() : null),
    enabled: api !== null,
  });
  const deposits = useQuery({
    queryKey: [...key, 'deposits', walletId, slot],
    queryFn: async () => (await wallet.listSidechainDeposits({ slot: slot ?? 0, walletId })).deposits,
    enabled: slot !== null && walletId !== '',
  });
  return { balance, overview, bundle, txs, deposits };
}

/** The page of the sidechain that the "name" search parameter names. Truthcoin has more tabs. */
export function ChainPage() {
  const params = useSearchParams();
  const name = params.get('name') ?? '';
  if (name !== 'truthcoin') {
    return <ChainOverview key={name} name={name} />;
  }
  const tab = parseTruthcoinTab(params.get('tab'));
  return <TruthcoinTabPage tab={tab} market={params.get('market')} outcome={params.get('outcome')} />;
}

function TruthcoinTabPage({ tab, market, outcome }: { tab: TruthcoinTab; market: string | null; outcome: string | null }) {
  if (tab === 'markets' && market) {
    return <MarketDetail key={market} marketId={market} initialOutcome={outcome !== null && /^\d+$/.test(outcome) ? Number(outcome) : null} />;
  }
  if (tab === 'markets') {
    return <MarketExplorer />;
  }
  if (tab === 'portfolio') {
    return <Portfolio />;
  }
  if (tab === 'create') {
    return <MarketCreate />;
  }
  if (tab === 'voting') {
    return <Voting />;
  }
  if (tab === 'channels') {
    return <Channels />;
  }
  if (tab === 'more') {
    return <TruthcoinMore />;
  }
  if (tab === 'simulator') {
    return <TruthcoinSimulatorPage />;
  }
  return <ChainOverview name="truthcoin" />;
}

function TruthcoinSimulatorPage() {
  const openPage = useTruthcoinOpen();
  return <VoteSimulator onBack={() => openPage('voting')} />;
}

/** The rows of the Activity of a chain under their group headings. */
function EntryGroups({
  groups,
  l1,
  ticker,
  now,
  onOpen,
}: {
  groups: [string, ChainEntry[]][];
  l1: string;
  ticker: Ticker;
  now: Date;
  onOpen: (txid: string) => void;
}) {
  return groups.map(([heading, rows]) => (
    <section key={heading} aria-label={heading}>
      <GroupTitle>{heading}</GroupTitle>
      <ul className="flex flex-col">
        {rows.map((e) => (
          <li key={e.txid}>
            <Row
              icon={chainEntryIcon(e)}
              accent={chainEntryPending(e)}
              title={chainEntryTitle(e, l1)}
              titleClassName={e.dropped ? 'text-ink-2' : undefined}
              subtitle={chainEntryDetail(e, now)}
              trailing={
                <Amount value={formatSignedCoin(e.sats)} detail={ticker.symbol} className={e.dropped ? 'text-ink-2' : undefined} />
              }
              onClick={() => onOpen(e.txid)}
            />
          </li>
        ))}
      </ul>
    </section>
  ));
}

const activityRows = 6;

/** The last rows of the chain wallet, for the Home page. */
function ActivityCard({
  entries,
  loading,
  error,
  l1,
  ticker,
  onOpen,
  onSeeAll,
}: {
  entries: ChainEntry[];
  loading: boolean;
  error: string | null;
  l1: string;
  ticker: Ticker;
  onOpen: (txid: string) => void;
  onSeeAll: () => void;
}) {
  const now = new Date();
  const groups = firstChainEntries(groupChainEntries(entries, now), activityRows);
  return (
    <Card>
      <SectionHead title="Activity" actions={<TextLink label="See All ›" onClick={onSeeAll} />} />
      <CardError error={error} />
      {loading ? (
        <SkeletonRows label="Waiting for the wallet history" />
      ) : groups.length === 0 ? (
        !error && <Empty>No activity yet</Empty>
      ) : (
        <EntryGroups groups={groups} l1={l1} ticker={ticker} now={now} onOpen={onOpen} />
      )}
    </Card>
  );
}

/** The receipt of one transaction of a sidechain wallet. */
function EntryReceipt({
  entry: e,
  chain,
  ticker,
  onClose,
  onBack,
}: {
  entry: ChainEntry;
  chain: string;
  ticker: Ticker;
  onClose: () => void;
  onBack?: () => void;
}) {
  const now = new Date();
  const incoming = e.sats >= 0n;
  const fee = ownFeeSats(e);
  const paid = paidSats(e);
  const feeOnly = !incoming && -e.sats <= fee;
  const color = chainHexColor(chain);
  return (
    <Receipt
      onClose={onClose}
      onBack={onBack}
      menu={[
        { label: 'Copy TXID', onSelect: () => void copyText(e.txid) },
        { label: 'Copy Amount', onSelect: () => void copyText(formatSignedCoin(e.sats)) },
      ]}
      icon={incoming ? 'arrowDown' : 'arrowUp'}
      accent={color === undefined}
      color={color}
      title={chainReceiptTitle(e, formatCoin(paid, ticker.symbol))}
      address={e.address}
      rows={
        <>
          <ValueRow label="Amount" value={formatSubunits(paid, ticker.subunit)} />
          {fee > 0n && !feeOnly ? (
            <ValueRow label="Fee" value={formatCoin(fee, ticker.symbol)} />
          ) : (
            !incoming && !feeOnly && <ValueRow label="Fee" value="Part of the amount" />
          )}
          <ValueRow label="TXID" value={shortId(e.txid)} title={e.txid} onClick={() => void copyText(e.txid)} />
        </>
      }
      steps={chainReceiptSteps(e, now)}
    />
  );
}

/** The Home page of one sidechain: its balance, the round actions, the drivechain events and its activity. */
export function ChainOverview({ name }: { name: string }) {
  const { ticker, coin } = useMoney();
  const binaries = useBinaries();
  const binary = binaries.data?.find((b) => b.name === name);
  const title = binary ? chainTitle(binary) : name;
  const slot = binary && binary.slot > 0 ? binary.slot : null;
  const api = useChainApi(name);
  const wallets = useWallets();
  const walletId = wallets.data?.activeWalletId ?? '';
  const thunder = name === 'thunder';
  const data = useChain(name, api, walletId, slot, !thunder);
  const walletBalance = useWalletBalance('thunder');
  const explorer = useClient(ExplorerService);
  const queryClient = useQueryClient();
  const walletSend = useWalletSend('thunder');
  const walletAddress = useReceiveAddress('thunder');
  const coins = useChainCoins('thunder');
  const [open, setOpen] = useState<Open>(null);
  const router = useRouter();

  const txList = useMemo<ChainWalletTx[]>(() => data.txs.data?.transactions ?? [], [data.txs.data]);
  const lookups = useQueries({
    queries: txList.map((tx) => ({
      queryKey: [...keys.chain(name), 'tx', tx.txid, tx.confirmed],
      queryFn: async () => {
        try {
          return (await explorer.getTransaction({ chain: name, txid: tx.txid })).transaction ?? null;
        } catch (e) {
          // The node keeps no transaction index, so an old transaction has no details.
          if (ConnectError.from(e).code === Code.NotFound) {
            return null;
          }
          throw e;
        }
      },
      staleTime: tx.confirmed ? Infinity : 0,
    })),
  });
  const blockTimes = useMemo(() => {
    const out = new Map<number, Date>();
    for (const b of data.overview.data?.blocks ?? []) {
      if (b.blockTime > 0n) {
        out.set(b.height, new Date(Number(b.blockTime) * 1000));
      }
    }
    return out;
  }, [data.overview.data]);
  const hasHistory = api?.walletTransactions !== undefined;
  const entries = chainEntries({
    txs: txList,
    lookups: lookups.map((l) => l.data ?? null),
    deposits: data.deposits.data ?? [],
    bundleTxids: data.bundle.data?.txids ?? new Set(),
    tipHeight: data.txs.data?.tipHeight ?? 0,
    blockTimes,
    hasHistory,
  });
  const lookupError = lookups.find((l) => l.error)?.error;
  const historyError = data.txs.error ?? data.deposits.error ?? lookupError;
  const historyLoading = hasHistory ? data.txs.isPending : data.deposits.isPending && slot !== null && walletId !== '';

  const balance = thunder ? walletBalance : data.balance;
  const confirmed = balance.data?.confirmedSats ?? null;
  const pending = balance.data?.pendingSats ?? 0n;
  const missing = binaries.data !== undefined && !binary;

  const addressQuery = useQuery({
    queryKey: [...keys.chain(name), 'receiveAddress'],
    queryFn: async () => (api ? api.newAddress() : null),
    enabled: !thunder && api !== null && open?.kind === 'receive',
    staleTime: Infinity,
  });
  const receive = thunder ? walletAddress : addressQuery;

  const transfer = api?.transfer;
  const onSend = thunder
    ? (to: string, amountSats: bigint) => walletSend.mutateAsync({ to, amountSats })
    : transfer
      ? async (to: string, amountSats: bigint) => {
          const txid = await transfer({ address: to, amountSats });
          await queryClient.invalidateQueries({ queryKey: keys.chain(name) });
          return txid;
        }
      : null;

  const close = () => setOpen(null);
  const selected = open?.kind === 'entry' ? entries.find((e) => e.txid === open.txid) : undefined;
  let panel = null;
  if (open?.kind === 'send' && api && onSend) {
    panel = <SendPanel title={title} available={confirmed} fee={api.withdrawFee} ticker={ticker} onSend={onSend} onClose={close} />;
  } else if (open?.kind === 'receive') {
    panel = (
      <ReceivePanel
        title={title}
        address={receive.data ?? null}
        error={receive.error ? errorText(receive.error) : null}
        loading={receive.isFetching}
        onNew={() => void receive.refetch()}
        onClose={close}
      />
    );
  } else if (open?.kind === 'move' && slot !== null) {
    panel = <MovePanel slot={slot} withdraw onClose={close} />;
  } else if (open?.kind === 'activity') {
    panel = (
      <Panel title="Activity" onClose={close}>
        <CardError error={historyError ? errorText(historyError) : null} />
        {entries.length === 0 && !historyLoading ? (
          <Empty>No activity yet</Empty>
        ) : (
          <EntryGroups
            groups={groupChainEntries(entries, new Date())}
            l1={ticker.name}
            ticker={ticker}
            now={new Date()}
            onOpen={(txid) => setOpen({ kind: 'entry', txid, back: true })}
          />
        )}
      </Panel>
    );
  } else if (open?.kind === 'entry' && selected) {
    panel = (
      <EntryReceipt
        entry={selected}
        chain={name}
        ticker={ticker}
        onClose={close}
        onBack={open.back ? () => setOpen({ kind: 'activity' }) : undefined}
      />
    );
  } else if (open?.kind === 'event') {
    panel = <DrivechainEventReceipt event={open.event} ticker={ticker} onClose={close} />;
  } else if (open?.kind === 'coins') {
    panel = <UtxosPanel coins={coins} onOpen={(coin) => setOpen({ kind: 'coin', coin, back: true })} onClose={close} />;
  } else if (open?.kind === 'coin') {
    panel = (
      <UtxoPanel
        coin={open.coin}
        coins={coins}
        onBack={open.back ? () => setOpen({ kind: 'coins' }) : undefined}
        onClose={close}
      />
    );
  }

  return (
    <Columns
      panel={panel}
      phonePage={open?.kind === 'move'}
      side={
        <ActivityCard
          entries={entries}
          loading={historyLoading}
          error={historyError ? errorText(historyError) : null}
          l1={ticker.name}
          ticker={ticker}
          onOpen={(txid) => setOpen({ kind: 'entry', txid, back: false })}
          onSeeAll={() => setOpen({ kind: 'activity' })}
        />
      }
    >
      <div className="flex flex-col gap-4">
        {missing ? (
          <Card>
            <Empty>{`${name} is not a sidechain of this node.`}</Empty>
          </Card>
        ) : (
          <>
            <Hero
              balance={confirmed === null ? null : coin(confirmed)}
              loading={balance.isPending && !balance.error}
              loadingText={`Waiting for ${title}`}
              error={balance.error ? errorText(balance.error) : null}
              other={confirmed === null ? undefined : <OtherUnit sats={confirmed} ticker={ticker} />}
              notes={pending > 0n ? [`${coin(pending)} pending`] : []}
              actions={
                <ActionRow>
                  <Action icon="arrowUp" label="Send" onClick={api && onSend ? () => setOpen({ kind: 'send' }) : null} />
                  <Action icon="arrowDown" label="Receive" onClick={api ? () => setOpen({ kind: 'receive' }) : null} />
                  <Action icon="arrowRightLeft" label="Move" onClick={slot !== null ? () => setOpen({ kind: 'move' }) : null} />
                  {name === 'truthcoin'
                    ? [
                        <Action key="markets" icon="scatterChart" label="Markets" onClick={() => router.push(truthcoinPath('markets'))} />,
                        <Action key="voting" icon="badgeCheck" label="Voting" onClick={() => router.push(truthcoinPath('voting'))} />,
                      ]
                    : null}
                </ActionRow>
              }
              footer={<AllChainsCard />}
            />
            {slot !== null && (
              <DrivechainActivitySection
                slot={slot}
                ticker={ticker}
                onOpen={(event) => setOpen({ kind: 'event', event })}
                onSeeAll={() => router.push(`${drivechainPath}?slot=${slot}`)}
              />
            )}
            {thunder && (
              <YourUtxosCard
                coins={coins}
                onSeeAll={() => setOpen({ kind: 'coins' })}
                onOpen={(coin) => setOpen({ kind: 'coin', coin, back: false })}
              />
            )}
          </>
        )}
      </div>
    </Columns>
  );
}
