'use client';

import { ConnectError } from '@connectrpc/connect';
import { skipToken, useQuery } from '@tanstack/react-query';
import { type ReactNode, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { ListCard, MenuButton, type MenuItem, Panel, type Pill, ToolPage } from '@/components/modern/page';
import { Amount, BigValue, Card, CardError, Empty, IconCircle, PillTabs, Row, ValueRow } from '@/components/modern/parts';
import { useBundleRows } from '@/components/sidechain-withdrawals';
import { copyText, Menu } from '@/components/ui';
import { ExplorerService, type Withdrawal } from '@/gen/explorer/v1/explorer_pb';
import { useAppRouter } from '@/lib/app-router';
import { useChainApi } from '@/lib/chain-api';
import { groupThousands, shortId } from '@/lib/format';
import { chainWithdrawalsPath } from '@/lib/nav';
import { keys, useBinaries, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import {
  abandonedTitle,
  abandonedWarning,
  attackTitle,
  attackWarning,
  sameWithdrawalHash,
  txidOrder,
} from '@/lib/sidechain-admin';
import { useMoney } from '@/lib/unit';
import {
  bundleFigures,
  bundlePayoutFigures,
  bundleSearchHint,
  bundleStatusText,
  bundleVotes,
  candidateNote,
  candidateWithdrawals,
  currentBundle,
  mainchainBundlesNote,
  myBundleWithdrawals,
  noBundledText,
  noCandidatesText,
  nodeLacksMethod,
  ownBundleHistory,
  ownBundleStatusLabel,
  shownBundleId,
  shownBundleTitle,
  type WithdrawalView,
  withdrawalViews,
} from '@/lib/withdrawal-explorer';

const refresh = 5_000;

/** The other byte order of a 64-character M6ID, or the text itself. */
function otherOrder(m6id: string): string {
  return /^[0-9a-fA-F]{64}$/.test(m6id) ? txidOrder(m6id) : m6id;
}

/** The bundle that the chain proposes next, with the withdrawals it collects. */
export function useNextBundle(chain: string) {
  const explorer = useClient(ExplorerService);
  return useQuery({
    queryKey: [...keys.chain(chain), 'nextBundle'],
    queryFn: () => explorer.getWithdrawals({ chain }),
    refetchInterval: refresh,
  });
}

/** The withdrawals of the bundle m6id in txid order, from the chain's node. */
function useBundleContents(chain: string, m6id: string | null) {
  const explorer = useClient(ExplorerService);
  return useQuery({
    queryKey: [...keys.chain(chain), 'bundleContents', m6id],
    queryFn: m6id === null ? skipToken : async () => (await explorer.getWithdrawals({ chain, m6id: otherOrder(m6id) })).bundle,
    staleTime: Infinity,
  });
}

/** The keys of this wallet's withdrawals in the next bundle. */
function useMyWithdrawals(chain: string, enabled: boolean) {
  const api = useChainApi(chain);
  const pendingBundleJson = api?.pendingBundleJson;
  const callRaw = api?.callRaw;
  return useQuery({
    queryKey: [...keys.chain(chain), 'myBundleWithdrawals'],
    queryFn:
      pendingBundleJson && callRaw && enabled
        ? async () => {
            const [bundle, addresses] = await Promise.all([pendingBundleJson(), callRaw('get_wallet_addresses', '[]')]);
            return myBundleWithdrawals(bundle, new Set(JSON.parse(addresses) as string[]));
          }
        : skipToken,
    refetchInterval: refresh,
  });
}

/** The bundles the chain built, from its node. unlisted is true for a node that cannot list them. */
function useOwnBundles(chain: string) {
  const callRaw = useChainApi(chain)?.callRaw;
  const query = useQuery({
    queryKey: [...keys.chain(chain), 'ownBundles'],
    queryFn: callRaw ? async () => ownBundleHistory(await callRaw('list_withdrawal_bundles', '[]')) : skipToken,
    refetchInterval: refresh,
    retry: false,
  });
  const unlisted = query.error !== null && nodeLacksMethod(ConnectError.from(query.error).rawMessage);
  return { ...query, unlisted };
}

type Open = { kind: 'history' } | { kind: 'withdrawal'; row: Withdrawal; maxWeight: number | null } | null;

/** The withdrawal bundle of a sidechain, or the withdrawals that wait for its next bundle. */
export function WithdrawalExplorerPage({ chain, view }: { chain: string; view: WithdrawalView }) {
  const slot = useBinaries().data?.find((b) => b.name === chain)?.slot ?? 0;
  return <ExplorerBody key={`${chain}:${slot}`} chain={chain} slot={slot} view={view} />;
}

function ExplorerBody({ chain, slot, view }: { chain: string; slot: number; view: WithdrawalView }) {
  const router = useAppRouter();
  const wallets = useWallets().data;
  const seedless = wallets?.wallets.find((w) => w.id === wallets.activeWalletId)?.seedless ?? false;
  const { coin } = useMoney();
  const amount = (sats: bigint) => (sats === 0n ? '—' : coin(sats));
  const history = useBundleRows(slot);
  const next = useNextBundle(chain);
  const [selected, setSelected] = useState<string | null>(null);
  const [hash, setHash] = useState('');
  const [mineOnly, setMineOnly] = useState(false);
  const [open, setOpen] = useState<Open>(null);
  const own = next.data?.bundle;
  const current = currentBundle(own, history.real);
  const records = history.rows.map((r) => r.bundle);
  const shown = shownBundleId(selected, current, records);
  const ownHolds = shown !== null && own?.present === true && sameWithdrawalHash(own.m6id, shown);
  const fetched = useBundleContents(chain, shown !== null && !ownHolds && !next.isPending ? shown : null);
  const contents = ownHolds ? own : fetched.data;
  const record = shown === null ? undefined : records.find((r) => sameWithdrawalHash(r.m6id, shown));
  const status =
    shown === null
      ? '—'
      : bundleStatusText({ m6id: shown, record, votes: history.votesFor(shown), threshold: history.threshold, current });
  const mine = useMyWithdrawals(chain, view === 'next' && mineOnly && !seedless);
  const showMine = mineOnly && !seedless;

  const setView = (v: WithdrawalView) => router.replace(chainWithdrawalsPath(chain, v));
  const select = (m6id: string) => {
    setSelected(m6id);
    setOpen(null);
  };
  const menu: MenuItem[] = [
    ...(view === 'next' && !seedless ? [{ label: 'Mine Only', checked: mineOnly, onSelect: () => setMineOnly(!mineOnly) }] : []),
    ...(view === 'bundle' && selected !== null ? [{ label: 'Current Bundle', onSelect: () => setSelected(null) }] : []),
    { label: 'Bundle History', onSelect: () => setOpen({ kind: 'history' }) },
  ];
  const pills: Pill[] = view === 'next' && showMine ? [{ label: 'Mine Only', onClear: () => setMineOnly(false) }] : [];

  const figures = view === 'bundle' && (
    <Card title={shownBundleTitle(shown, selected)}>
      {shown !== null && <ValueRow label="Hash" value={shortenId(shown)} title={shown} onClick={() => void copyText(shown)} />}
      {bundleFigures({ shown, record, contents, status, amount }).map(([label, value]) => (
        <ValueRow key={label} label={label} value={value} />
      ))}
    </Card>
  );
  const warnings = [
    ...(history.attacks.length > 0 ? [{ key: 'attack', title: attackTitle(history.attacks.length), text: attackWarning, ids: history.attacks }] : []),
    ...(history.abandoned.length > 0
      ? [{ key: 'abandoned', title: abandonedTitle(history.abandoned.length), text: abandonedWarning, ids: history.abandoned }]
      : []),
  ];

  let panel = null;
  if (open?.kind === 'history') {
    panel = (
      <HistoryPanel
        chain={chain}
        slot={slot}
        current={current}
        amount={amount}
        onShow={(m6id) => {
          select(m6id);
          setView('bundle');
        }}
        onClose={() => setOpen(null)}
      />
    );
  } else if (open?.kind === 'withdrawal') {
    panel = <WithdrawalPanel row={open.row} maxWeight={open.maxWeight} amount={amount} onClose={() => setOpen(null)} />;
  }

  const bundled = view === 'bundle' && (
    <ListCard
      title="Withdrawals Bundled"
      error={shown === null ? null : fetched.error ? errorText(fetched.error) : null}
      empty={noBundledText({
        shown,
        ownKnown: next.data !== undefined && !(next.error !== null && history.unjudged),
        ownError: next.error ? errorText(next.error) : null,
        contents,
        contentsError: fetched.error ? errorText(fetched.error) : null,
      })}
    >
      {(shown === null ? [] : (contents?.withdrawals ?? [])).map((row) => (
        <WithdrawalRow
          key={`${row.mainAddress}:${row.cumulativeWeight}`}
          row={row}
          maxWeight={null}
          amount={amount}
          onOpen={() => setOpen({ kind: 'withdrawal', row, maxWeight: null })}
        />
      ))}
    </ListCard>
  );
  const candidates = candidateWithdrawals(own, showMine ? (mine.data ?? []) : null);
  const maxWeight = own?.present ? own.maxWeight : null;
  const nextList = view === 'next' && (
    <ListCard
      title="Candidate Withdrawals"
      top={<p className="pb-2 text-[14px] leading-[1.25] text-ink-2 line-clamp-3">{candidateNote}</p>}
      error={next.error ? errorText(next.error) : showMine && mine.error ? errorText(mine.error) : null}
      empty={noCandidatesText({ read: !next.isPending, mineOnly: showMine, present: own?.present ?? false })}
    >
      {candidates.map((row) => (
        <WithdrawalRow
          key={`${row.mainAddress}:${row.cumulativeWeight}`}
          row={row}
          maxWeight={maxWeight}
          amount={amount}
          onOpen={() => setOpen({ kind: 'withdrawal', row, maxWeight })}
        />
      ))}
    </ListCard>
  );

  return (
    <ToolPage
      title="Withdrawal Explorer"
      search={
        view === 'bundle'
          ? {
              query: hash,
              onQuery: setHash,
              placeholder: bundleSearchHint,
              onSubmit: () => (hash.trim() === '' ? setSelected(null) : setSelected(hash.trim())),
            }
          : undefined
      }
      actions={<MenuButton icon="ellipsis" label="More actions" items={menu} />}
      pills={pills}
      tabs={<PillTabs tabs={withdrawalViews} selected={view} onChange={setView} onCard={false} />}
      side={figures || undefined}
      panel={panel}
    >
      {view === 'bundle' &&
        warnings.map((w) => (
          <Card key={w.key}>
            <p className="line-clamp-3 text-[18px] leading-[1.25] font-semibold">{w.title}</p>
            <div className="h-2" />
            <CardError error={w.text} />
            {w.ids.map((id) => (
              <CopyMenu key={id} label="Copy Hash" text={id}>
                <Row
                  icon="triangleAlert"
                  title={shortId(id)}
                  trailing={
                    <span className="shrink-0 text-[16px] leading-[1.25] text-negative">
                      {`${bundleVotes(history.votesFor(id), history.threshold)} ACKs`}
                    </span>
                  }
                  onClick={() => select(id)}
                />
              </CopyMenu>
            ))}
          </Card>
        ))}
      {figures && <div className="@min-[820px]:hidden">{figures}</div>}
      {bundled}
      {nextList}
    </ToolPage>
  );
}

/** A right click on children opens a menu that copies text. */
function CopyMenu({ label, text, children }: { label: string; text: string; children: ReactNode }) {
  return (
    <Menu
      align="right"
      items={[{ label, onSelect: () => void copyText(text) }]}
      trigger={(toggle) => (
        <div
          onContextMenu={(e) => {
            e.preventDefault();
            toggle();
          }}
        >
          {children}
        </div>
      )}
    />
  );
}

/** The first and last 8 characters of a long hash. */
function shortenId(id: string): string {
  return id.length <= 20 ? id : `${id.slice(0, 8)}…${id.slice(-8)}`;
}

/** One withdrawal of a bundle. With maxWeight, it shows the weight of the bundle up to this row. */
function WithdrawalRow({
  row,
  maxWeight,
  amount,
  onOpen,
}: {
  row: Withdrawal;
  maxWeight: number | null;
  amount: (sats: bigint) => string;
  onOpen: () => void;
}) {
  const weight = maxWeight === null ? '' : `${groupThousands(row.cumulativeWeight)} / ${groupThousands(maxWeight)}`;
  const tooHeavy = maxWeight !== null && row.cumulativeWeight > maxWeight;
  return (
    <CopyMenu label="Copy Address" text={row.mainAddress}>
      <Row
        icon="arrowUp"
        title={shortId(row.mainAddress)}
        subtitle={`${amount(row.mainFeeSats)} fee`}
        trailing={<Amount value={amount(row.valueSats)} detail={weight} className={tooHeavy ? 'text-negative' : undefined} />}
        chevron
        onClick={onOpen}
      />
    </CopyMenu>
  );
}

function WithdrawalPanel({
  row,
  maxWeight,
  amount,
  onClose,
}: {
  row: Withdrawal;
  maxWeight: number | null;
  amount: (sats: bigint) => string;
  onClose: () => void;
}) {
  return (
    <Panel title="Withdrawal" onClose={onClose}>
      <BigValue value={amount(row.valueSats)} />
      <ValueRow label="Destination" value={shortId(row.mainAddress)} title={row.mainAddress} onClick={() => void copyText(row.mainAddress)} />
      <ValueRow label="Mainchain Fee" value={amount(row.mainFeeSats)} />
      {maxWeight !== null && (
        <ValueRow label="Bundle Weight" value={`${groupThousands(row.cumulativeWeight)} / ${groupThousands(maxWeight)}`} />
      )}
    </Panel>
  );
}

/** The bundles that the chain built, or those the mainchain saw for a node that cannot list its own. A tap shows one. */
function HistoryPanel({
  chain,
  slot,
  current,
  amount,
  onShow,
  onClose,
}: {
  chain: string;
  slot: number;
  current: string | null;
  amount: (sats: bigint) => string;
  onShow: (m6id: string) => void;
  onClose: () => void;
}) {
  const own = useOwnBundles(chain);
  const history = useBundleRows(slot);
  if (own.unlisted) {
    const rows = [...history.rows].sort((a, b) => b.bundle.blockHeight - a.bundle.blockHeight);
    return (
      <Panel title="Sidechain Withdrawal History" onClose={onClose}>
        <p className="text-[14px] leading-[1.25] text-ink-2 line-clamp-3">{mainchainBundlesNote}</p>
        {rows.length === 0 && (
          <Empty>{history.error ?? (history.loading ? 'Reading the bundle history' : 'No withdrawal bundles yet')}</Empty>
        )}
        {rows.map(({ bundle }) => {
          const id = txidOrder(bundle.m6id);
          const warning = history.isAttack(bundle.m6id) || history.isAbandoned(bundle.m6id);
          const payout = bundlePayoutFigures(bundle, undefined);
          return (
            <Row
              key={bundle.m6id}
              icon="layers"
              leading={warning ? <IconCircle icon="triangleAlert" className="text-negative" /> : undefined}
              title={shortId(id)}
              titleClassName={warning ? 'text-negative' : undefined}
              subtitle={`Mainchain block ${groupThousands(bundle.blockHeight)}`}
              trailing={
                <Amount
                  value={payout.error ? 'Cannot read' : payout.totalSats === null ? '—' : amount(payout.totalSats)}
                  detail={bundleStatusText({
                    m6id: id,
                    record: bundle,
                    votes: history.votesFor(bundle.m6id),
                    threshold: history.threshold,
                    current,
                  })}
                />
              }
              chevron
              onClick={() => onShow(id)}
            />
          );
        })}
      </Panel>
    );
  }
  const rows = own.data ?? [];
  return (
    <Panel title="Sidechain Withdrawal History" onClose={onClose}>
      <CardError error={own.error ? errorText(own.error) : null} />
      {rows.length === 0 && <Empty>{own.isPending ? 'Reading the bundles' : 'No withdrawal bundles yet'}</Empty>}
      {rows.map((row) => (
        <Row
          key={row.m6id}
          icon="layers"
          title={shortId(row.m6id)}
          subtitle={`Sidechain block ${groupThousands(row.heightCreated)}`}
          trailing={<Amount value={amount(row.totalSats)} detail={ownBundleStatusLabel(row.status)} />}
          chevron
          onClick={() => onShow(row.m6id)}
        />
      ))}
    </Panel>
  );
}

