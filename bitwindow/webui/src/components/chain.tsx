'use client';

import { useSearchParams } from 'next/navigation';
import { useState } from 'react';
import { BitNamesPage } from '@/components/bitnames';
import { UtxoPanel, UtxosPanel, useChainCoins, YourUtxosCard } from '@/components/chain-coins';
import { useChainHero } from '@/components/chain-hero';
import { ChainActivityPage, EntryGroups, EntryReceipt } from '@/components/chain-history';
import { ChainMorePage } from '@/components/chain-more';
import { PrefetchSwaps, SwapsPage } from '@/components/coinshift-swaps';
import { Columns, } from '@/components/modern/page';
import {
  Action,
  Card,
  CardError,
  Empty,
  Note,
  SectionHead,
  SkeletonRows,
  Link as TextLink,
} from '@/components/modern/parts';
import { Channels } from '@/components/truthcoin-channels';
import { MarketCreate } from '@/components/truthcoin-create';
import { TruthcoinHomeCards } from '@/components/truthcoin-home';
import { MarketDetail } from '@/components/truthcoin-market';
import { MarketExplorer } from '@/components/truthcoin-markets';
import { useTruthcoinOpen } from '@/components/truthcoin-parts';
import { Portfolio } from '@/components/truthcoin-portfolio';
import { VoteSimulator } from '@/components/truthcoin-simulator';
import { Voting } from '@/components/truthcoin-voting';
import { WithdrawalExplorerPage } from '@/components/withdrawal-explorer';
import { useAppRouter } from '@/lib/app-router';
import { parseBitNamesView } from '@/lib/bitnames';
import {
  type ChainEntry,
  firstChainEntries,
  groupChainEntries,
} from '@/lib/chain-home';
import { publicMode, truthcoinFeatureInMode } from '@/lib/mode';
import { chainActivityPath, coinshiftSwapsPath } from '@/lib/nav';
import { usePhone } from '@/lib/phone';
import { parseTruthcoinTab, type TruthcoinTab, truthcoinPath } from '@/lib/truthcoin';
import type { ChainCoin } from '@/lib/wallet';
import { parseWithdrawalView } from '@/lib/withdrawal-explorer';

type Open =
  | { kind: 'send' }
  | { kind: 'receive' }
  | { kind: 'move' }
  | { kind: 'entry'; txid: string; entry?: ChainEntry }
  | { kind: 'coins' }
  | { kind: 'coin'; coin: ChainCoin; back: boolean }
  | null;

/** The page of the sidechain that the "name" search parameter names. Truthcoin has more tabs. */
export function ChainPage() {
  const params = useSearchParams();
  const name = params.get('name') ?? '';
  if (params.get('tab') === 'activity') {
    return <ChainActivityPage key={name} name={name} />;
  }
  if (params.get('tab') === 'more') {
    return <ChainMorePage key={name} name={name} />;
  }
  if (params.get('tab') === 'withdrawals') {
    return <WithdrawalExplorerPage key={name} chain={name} view={parseWithdrawalView(params.get('view'))} />;
  }
  if (name === 'coinshift' && params.get('tab') === 'swaps') {
    return <SwapsPage />;
  }
  if (name === 'bitnames' && publicMode) {
    return <BitNamesPage view={parseBitNamesView(params)} />;
  }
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
  if (tab === 'create' && truthcoinFeatureInMode('createMarket')) {
    return <MarketCreate />;
  }
  if (tab === 'voting') {
    return <Voting />;
  }
  if (tab === 'channels' && truthcoinFeatureInMode('channels')) {
    return <Channels />;
  }
  if (tab === 'simulator' && truthcoinFeatureInMode('simulator')) {
    return <TruthcoinSimulatorPage />;
  }
  return <ChainOverview name="truthcoin" />;
}

function TruthcoinSimulatorPage() {
  const openPage = useTruthcoinOpen();
  return <VoteSimulator onBack={() => openPage('voting')} />;
}

const activityRows = 6;

/** The last rows of the chain wallet, for the Home page. */
function ActivityCard({
  title,
  entries,
  loading,
  error,
  note,
  l1,
  onOpen,
  onSeeAll,
}: {
  title: string;
  entries: ChainEntry[];
  loading: boolean;
  error: string | null;
  note: string | null;
  l1: string;
  onOpen: (txid: string) => void;
  onSeeAll: () => void;
}) {
  const now = new Date();
  const groups = firstChainEntries(groupChainEntries(entries, now), activityRows);
  return (
    <Card>
      <SectionHead title={title} actions={<TextLink label="See All ›" onClick={onSeeAll} />} />
      <CardError error={error} />
      {loading ? (
        <SkeletonRows label="Waiting for the wallet history" />
      ) : groups.length === 0 ? (
        !error && <Empty>No activity yet</Empty>
      ) : (
        <EntryGroups groups={groups} l1={l1} now={now} onOpen={onOpen} />
      )}
      {note && <Note>{note}</Note>}
    </Card>
  );
}

/** The Home page of one sidechain: its balance, the round actions, the drivechain events and its activity. */
export function ChainOverview({ name }: { name: string }) {
  const coins = useChainCoins('thunder');
  const [open, setOpen] = useState<Open>(null);
  const close = () => setOpen(null);
  const { title, ticker, missing, history, panel: heroPanel, hero } = useChainHero(name, open, setOpen, close, undefined, (entry) =>
    setOpen({ kind: 'entry', txid: entry.txid, entry }),
  );
  const router = useAppRouter();
  const phone = usePhone();
  const truthcoinPhone = phone && name === 'truthcoin';
  const thunder = name === 'thunder';
  const entries = history.entries;

  const selected = open?.kind === 'entry' ? (entries.find((e) => e.txid === open.txid) ?? open.entry) : undefined;
  let panel = heroPanel;
  if (open?.kind === 'entry' && selected) {
    panel = (
      <EntryReceipt entry={selected} chain={name} onClose={close} />
    );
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
    >
      <div className="flex flex-col gap-4">
        {name === 'coinshift' && <PrefetchSwaps />}
        {missing ? (
          <Card>
            <Empty>{`${name} is not a sidechain of this node.`}</Empty>
          </Card>
        ) : (
          <>
            {hero([
              ...(name === 'coinshift'
                ? [<Action key="swap" icon="arrowDownUp" label="Swap" onClick={() => router.push(coinshiftSwapsPath)} />]
                : []),
              ...(name === 'truthcoin' && !truthcoinPhone
                ? [
                    <Action key="markets" icon="scatterChart" label="Markets" onClick={() => router.push(truthcoinPath('markets'))} />,
                    <Action key="voting" icon="badgeCheck" label="Voting" onClick={() => router.push(truthcoinPath('voting'))} />,
                  ]
                : []),
            ])}
            {truthcoinPhone ? (
              <TruthcoinHomeCards />
            ) : (
              <ActivityCard
                title={`Your ${title} Activity`}
                entries={entries}
                loading={history.loading}
                error={history.error}
                note={history.note}
                l1={ticker.name}
                onOpen={(txid) => setOpen({ kind: 'entry', txid })}
                onSeeAll={() => router.push(chainActivityPath(name))}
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
