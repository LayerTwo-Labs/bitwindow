'use client';

import { useQueries, useQuery, useQueryClient } from '@tanstack/react-query';
import Link from 'next/link';
import { useSearchParams } from 'next/navigation';
import { useMemo, useState } from 'react';
import { BookIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { ReceivePanel, SendPanel } from '@/components/chain-transfer';
import { DepositForm } from '@/components/sidechain-deposit';
import { Channels } from '@/components/truthcoin-channels';
import { MarketCreate } from '@/components/truthcoin-create';
import { MarketDetail } from '@/components/truthcoin-market';
import { MarketExplorer } from '@/components/truthcoin-markets';
import { Portfolio } from '@/components/truthcoin-portfolio';
import { Voting } from '@/components/truthcoin-voting';
import { TxTable, type TxRow } from '@/components/tx-table';
import {
  AmountBlock,
  Button,
  Card,
  DetailGroup,
  DetailLine,
  FieldLabel,
  InlineError,
  MaxButton,
  SidePanel,
  Stat,
  TextInput,
  copyText,
  cx,
} from '@/components/ui';
import { ExplorerService, Kind } from '@/gen/explorer/v1/explorer_pb';
import { type BinaryStatusMsg, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { type ChainApi, type ChainWalletTx, useChainApi } from '@/lib/chain-api';
import {
  coinInputText,
  confirmationsText,
  formatCoin,
  formatDateTime,
  formatSignedCoin,
  formatSubunits,
  groupThousands,
  parseCoin,
  shortAddress,
  shortId,
  timeAgo,
} from '@/lib/format';
import { usePhone } from '@/lib/phone';
import { keys, useBinaries, useNetwork, useSync, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { binaryTypeOf, chainTitle, parsePendingBundle, sidechainName, withdrawMainFeeSats } from '@/lib/sidechains';
import type { Ticker } from '@/lib/ticker';
import { parseTruthcoinTab, type TruthcoinTab, truthcoinNavTab, truthcoinPath, truthcoinTabs } from '@/lib/truthcoin';

type Panel = { kind: 'deposit' } | { kind: 'withdraw' } | { kind: 'send' } | { kind: 'receive' } | { kind: 'tx'; txid: string } | null;

type ChainRow = TxRow & { kind: 'deposit' | 'withdrawal' | 'in' | 'out'; confirmations: number | null; feeSats: bigint };

function useChain(name: string, api: ChainApi | null, walletId: string, slot: number | null) {
  const orchestrator = useClient(OrchestratorService);
  const explorer = useClient(ExplorerService);
  const wallet = useClient(WalletManagerService);
  const type = binaryTypeOf(name);
  const key = keys.chain(name);
  const balance = useQuery({
    queryKey: [...key, 'balance'],
    queryFn: () => orchestrator.getSidechainBalance({ sidechain: type ?? undefined }),
    enabled: type !== null,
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

/** The tabs of the Truthcoin pages, as pills over the page. */
export function TruthcoinTabs({ tab }: { tab: TruthcoinTab }) {
  const active = truthcoinNavTab(tab);
  return (
    <nav aria-label="Truthcoin" className="flex shrink-0 gap-2 overflow-x-auto [scrollbar-width:none]">
      {truthcoinTabs.map((t) => (
        <Link
          key={t.tab}
          href={truthcoinPath(t.tab)}
          aria-current={t.tab === active ? 'page' : undefined}
          className={cx(
            'flex h-9 shrink-0 items-center rounded-full px-4 text-[14px]',
            t.tab === active ? 'bg-surface font-semibold text-ink' : 'text-ink-2 hover:text-ink',
          )}
        >
          {t.label}
        </Link>
      ))}
    </nav>
  );
}

/** The page of the sidechain that the "name" search parameter names. Truthcoin has more tabs. */
export function ChainPage() {
  const params = useSearchParams();
  const name = params.get('name') ?? '';
  if (name !== 'truthcoin') {
    return <ChainOverview key={name} name={name} />;
  }
  const tab = parseTruthcoinTab(params.get('tab'));
  return (
    <>
      <TruthcoinTabs tab={tab} />
      <TruthcoinTabPage tab={tab} market={params.get('market')} outcome={params.get('outcome')} />
    </>
  );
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
  return <ChainOverview name="truthcoin" />;
}

/** The page of one sidechain: its balance, its transactions, deposit and withdraw. */
export function ChainOverview({ name }: { name: string }) {
  const network = useNetwork();
  const ticker = network.ticker;
  const binaries = useBinaries();
  const binary = binaries.data?.find((b) => b.name === name);
  const title = binary ? chainTitle(binary) : name;
  const slot = binary && binary.slot > 0 ? binary.slot : null;
  const api = useChainApi(name);
  const wallets = useWallets();
  const walletId = wallets.data?.activeWalletId ?? '';
  const data = useChain(name, api, walletId, slot);
  const sync = useSync().data?.sidechains.find((s) => sidechainName(s.type) === name)?.sync;
  const explorer = useClient(ExplorerService);
  const [panel, setPanel] = useState<Panel>(null);
  const phone = usePhone();
  const [now] = useState(() => new Date());

  const txList = useMemo<ChainWalletTx[]>(() => data.txs.data?.transactions ?? [], [data.txs.data]);
  const lookups = useQueries({
    queries: txList.map((tx) => ({
      queryKey: [...keys.chain(name), 'tx', tx.txid, tx.confirmed],
      queryFn: async () => {
        try {
          return (await explorer.getTransaction({ chain: name, txid: tx.txid })).transaction ?? null;
        } catch {
          return null;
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

  const depositList = data.deposits.data ?? [];
  const depositByTxid = new Map(depositList.map((d) => [d.txid, d]));
  const tip = data.txs.data?.tipHeight ?? 0;
  const hasHistory = api?.walletTransactions !== undefined;

  const rows: ChainRow[] = hasHistory
    ? txList.map((tx, i) => {
        const info = lookups[i]?.data ?? null;
        const deposit = depositByTxid.get(tx.txid);
        const withdrawal = info?.kind === Kind.WITHDRAWAL || data.bundle.data?.txids.has(tx.txid);
        const kind = deposit ? 'deposit' : withdrawal ? 'withdrawal' : tx.valueSats > 0n ? 'in' : 'out';
        const heightOf = tx.blockHeight || info?.blockHeight || 0;
        const confirmations = tx.confirmed && heightOf > 0 && tip >= heightOf ? tip - heightOf + 1 : null;
        const time =
          tx.blockTime > 0n
            ? new Date(Number(tx.blockTime) * 1000)
            : info && info.blockTime > 0n
              ? new Date(Number(info.blockTime) * 1000)
              : (blockTimes.get(heightOf) ?? (deposit ? new Date(deposit.createdAt) : null));
        let address = '';
        if (deposit) {
          address = deposit.destination;
        } else if (info) {
          const outputs = info.outputs;
          address =
            (withdrawal ? outputs.find((o) => o.mainAddress)?.mainAddress : undefined) ?? outputs[0]?.address ?? '';
        }
        return {
          txid: tx.txid,
          kind,
          title: { deposit: 'Deposit', withdrawal: 'Withdrawal', in: 'Transfer in', out: 'Transfer out' }[kind],
          tone: tx.confirmed ? 'success' : 'warning',
          status: tx.confirmed ? 'Confirmed' : 'Unconfirmed',
          statusDetail: confirmations !== null ? confirmationsText(confirmations) : tx.confirmed ? '' : '0 confirmations',
          address,
          addressText: address ? shortAddress(address, 4, 4) : '-',
          time,
          netSats: tx.valueSats,
          feeSats: tx.feeSats || info?.feeSats || 0n,
          confirmations,
        };
      })
    : depositList.map((d) => ({
        txid: d.txid,
        kind: 'deposit',
        title: 'Deposit',
        tone: d.droppedAt ? 'error' : d.confirmations > 0 ? 'success' : 'warning',
        status: d.droppedAt ? 'Dropped' : d.confirmations > 0 ? 'Confirmed' : 'Unconfirmed',
        statusDetail: d.droppedAt ? '' : confirmationsText(d.confirmations),
        address: d.destination,
        addressText: d.destination ? shortAddress(d.destination, 4, 4) : '-',
        time: d.createdAt ? new Date(d.createdAt) : null,
        netSats: d.amountSats,
        feeSats: d.feeSats,
        confirmations: d.confirmations,
      }));
  rows.sort((a, b) => (b.time?.getTime() ?? Infinity) - (a.time?.getTime() ?? Infinity));

  const selected = panel?.kind === 'tx' ? (rows.find((r) => r.txid === panel.txid) ?? null) : null;
  const newest = rows.find((r) => r.time);
  const since = now.getTime() - 30 * 86400_000;
  const recentDeposits = depositList
    .filter((d) => !d.droppedAt && new Date(d.createdAt).getTime() >= since)
    .reduce((sum, d) => sum + d.amountSats, 0n);
  const confirmed = data.balance.data?.confirmedSats ?? null;
  const actionWidth = api?.transfer ? 'sm:w-[104px]' : 'w-[104px]';
  const loadError = data.balance.error ?? (binaries.data && !binary ? new Error(`${name} is not a sidechain of this node.`) : null);

  return (
    <>
      <Card className="flex shrink-0 flex-wrap items-center gap-x-8 gap-y-4 px-4 py-[14px]">
        <AmountBlock
          className="w-full sm:w-[361px]"
          label={`In ${title}`}
          amount={data.balance.error ? '-' : confirmed !== null ? formatCoin(confirmed, ticker.symbol) : '…'}
          subunits={confirmed !== null ? formatSubunits(confirmed, ticker.subunit) : undefined}
        />
        <div className="flex min-w-0 flex-1 basis-full flex-wrap items-center gap-x-8 gap-y-2 sm:basis-0">
          <Stat label="Slot" value={slot !== null ? `${slot}` : '-'} loading={binaries.data === undefined} />
          <Stat
            label="Block"
            value={sync && !sync.error ? groupThousands(sync.blocks) : '-'}
            loading={sync === undefined && binary?.connected === true}
          />
          <Stat
            label="Pending withdrawals"
            value={data.bundle.error || !api?.pendingBundleJson ? '-' : formatCoin(data.bundle.data?.totalSats ?? 0n)}
            loading={data.bundle.isPending && api !== null}
          />
          <Stat
            label="Deposits, 30 days"
            value={data.deposits.error ? '-' : formatCoin(recentDeposits)}
            loading={data.deposits.isPending && slot !== null && walletId !== ''}
          />
          <Stat
            label="Last activity"
            value={data.txs.error ? '-' : newest?.time ? timeAgo(newest.time, now) : 'None'}
            loading={data.txs.isPending && api !== null}
          />
        </div>
        <div className={api?.transfer ? 'grid w-full grid-cols-2 gap-2 sm:flex sm:w-auto sm:shrink-0' : 'flex shrink-0 gap-2'}>
          <Button className={actionWidth} disabled={slot === null} onClick={() => setPanel({ kind: 'deposit' })}>
            Deposit
          </Button>
          {api?.withdraw && (
            <Button variant="secondary" className={actionWidth} onClick={() => setPanel({ kind: 'withdraw' })}>
              Withdraw
            </Button>
          )}
          {api?.transfer && (
            <>
              <Button variant="secondary" className="sm:w-[104px]" onClick={() => setPanel({ kind: 'send' })}>
                Send
              </Button>
              <Button variant="secondary" className="sm:w-[104px]" onClick={() => setPanel({ kind: 'receive' })}>
                Receive
              </Button>
            </>
          )}
        </div>
      </Card>
      {loadError && <InlineError>{errorText(loadError)}</InlineError>}
      <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
        <div className={phone && panel ? 'hidden' : 'contents'}>
          <TxTable
            rows={rows}
            unit={ticker.symbol}
            loading={hasHistory ? data.txs.isPending : data.deposits.isPending && slot !== null && walletId !== ''}
            error={data.txs.error ? errorText(data.txs.error) : data.deposits.error ? errorText(data.deposits.error) : null}
            selected={selected?.txid ?? null}
            onSelect={(txid) => setPanel(txid ? { kind: 'tx', txid } : null)}
            csvName={`bitwindow-${name}-transactions.csv`}
          />
        </div>
        {panel?.kind === 'deposit' && slot !== null && (
          <SidePanel title={`Deposit to ${title}`} onClose={() => setPanel(null)}>
            <DepositForm slot={slot} name={title} binary={binary} compact />
          </SidePanel>
        )}
        {panel?.kind === 'withdraw' && api?.withdraw && binary && (
          <WithdrawPanel
            binary={binary}
            api={api}
            available={confirmed}
            ticker={ticker}
            onClose={() => setPanel(null)}
          />
        )}
        {panel?.kind === 'send' && api?.transfer && (
          <SendPanel name={name} title={title} api={api} available={confirmed} ticker={ticker} onClose={() => setPanel(null)} />
        )}
        {panel?.kind === 'receive' && api && <ReceivePanel name={name} title={title} api={api} onClose={() => setPanel(null)} />}
        {selected && <ChainTxPanel row={selected} ticker={ticker} onClose={() => setPanel(null)} />}
      </div>
    </>
  );
}

function ChainTxPanel({ row, ticker, onClose }: { row: ChainRow; ticker: Ticker; onClose: () => void }) {
  const abs = row.netSats < 0n ? -row.netSats : row.netSats;
  return (
    <SidePanel title={row.title} onClose={onClose}>
      <AmountBlock
        amount={formatSignedCoin(row.netSats, ticker.symbol)}
        subunits={formatSubunits(abs, ticker.subunit)}
        amountClassName={row.netSats > 0n ? 'text-positive' : undefined}
      />
      <DetailGroup title="Details">
        <DetailLine label="Status" value={row.statusDetail ? `${row.status} · ${row.statusDetail}` : row.status} />
        {row.time && <DetailLine label="Date" value={formatDateTime(row.time)} />}
        {row.address && (
          <DetailLine
            label={row.kind === 'withdrawal' ? 'L1 address' : 'Address'}
            value={shortAddress(row.address, 10, 6)}
            title={row.address}
          />
        )}
        <DetailLine
          label="TXID"
          value={
            <button type="button" className="font-semibold hover:text-accent" onClick={() => void copyText(row.txid)}>
              {shortId(row.txid)}
            </button>
          }
          title={row.txid}
        />
        {row.feeSats > 0n && <DetailLine label="Fee" value={formatCoin(row.feeSats, ticker.symbol)} />}
      </DetailGroup>
    </SidePanel>
  );
}

function WithdrawPanel({
  binary,
  api,
  available,
  ticker,
  onClose,
}: {
  binary: BinaryStatusMsg;
  api: ChainApi;
  available: bigint | null;
  ticker: Ticker;
  onClose: () => void;
}) {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const wallets = useWallets();
  const [address, setAddress] = useState('');
  const [amount, setAmount] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [sent, setSent] = useState<string | null>(null);
  const title = chainTitle(binary);
  const sats = parseCoin(amount);
  const sideFee = api.withdrawFee.kind === 'fixed' ? api.withdrawFee.sats : api.withdrawFee.reserveSats;
  const fees = sideFee + withdrawMainFeeSats;
  const after = available !== null ? available - (sats ?? 0n) - fees : null;
  const walletName = wallets.data?.wallets.find((w) => w.id === wallets.data?.activeWalletId)?.name ?? '';
  const invalid = amount.trim() !== '' && (sats === null || sats <= 0n);
  const tooMuch = after !== null && sats !== null && after < 0n;

  const ownAddress = async () => {
    setError(null);
    try {
      setAddress((await wallet.getNewAddress({})).address);
    } catch (err) {
      setError(errorText(err));
    }
  };

  const withdraw = async () => {
    if (sats === null || sats <= 0n || !address.trim() || !api.withdraw) {
      return;
    }
    setBusy(true);
    setError(null);
    setSent(null);
    try {
      setSent(await api.withdraw({ address: address.trim(), amountSats: sats, mainFeeSats: withdrawMainFeeSats }));
      setAmount('');
      await queryClient.invalidateQueries({ queryKey: keys.chain(binary.name) });
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <SidePanel title="Withdraw to L1" onClose={onClose}>
      <div>
        <FieldLabel htmlFor="withdraw-address">L1 address</FieldLabel>
        <TextInput
          id="withdraw-address"
          value={address}
          onChange={(e) => setAddress(e.target.value)}
          trailing={
            <button
              type="button"
              aria-label="Use an address of this wallet"
              title="Use an address of this wallet"
              className="text-ink-2 hover:text-ink"
              onClick={() => void ownAddress()}
            >
              <BookIcon size={16} />
            </button>
          }
        />
      </div>
      <div>
        <FieldLabel htmlFor="withdraw-amount">Amount ({ticker.symbol})</FieldLabel>
        <TextInput
          id="withdraw-amount"
          inputMode="decimal"
          value={amount}
          onChange={(e) => setAmount(e.target.value)}
          trailing={
            <MaxButton
              onClick={() => available !== null && setAmount(coinInputText(available - fees > 0n ? available - fees : 0n))}
            />
          }
        />
      </div>
      {invalid && <InlineError>Type an amount above 0.</InlineError>}
      {tooMuch && <InlineError>{`The amount and the fees are more than the ${title} balance.`}</InlineError>}
      <AmountBlock
        label="You withdraw"
        amount={formatCoin(sats ?? 0n, ticker.symbol)}
        subunits={formatSubunits(sats ?? 0n, ticker.subunit)}
      />
      <DetailGroup>
        <DetailLine label="From" value={walletName ? `${title} · ${walletName}` : title} />
        <DetailLine label="Paid out in" value="Next withdrawal bundle" />
        {api.withdrawFee.kind === 'fixed' ? (
          <DetailLine label={`${title} fee`} value={formatCoin(api.withdrawFee.sats)} />
        ) : (
          <DetailLine label="Network fee" value={`${api.withdrawFee.satPerByte} sat/byte`} />
        )}
        <DetailLine label="Mainchain fee" value={formatCoin(withdrawMainFeeSats)} />
        {api.withdrawFee.kind === 'fixed' && <DetailLine label="Total fees" value={formatCoin(fees)} />}
        <DetailLine label={`${title} balance after`} value={after !== null ? formatCoin(after) : '-'} />
      </DetailGroup>
      <Button
        className="w-full"
        busy={busy}
        disabled={!address.trim() || sats === null || sats <= 0n || tooMuch}
        onClick={withdraw}
      >
        Withdraw
      </Button>
      <InlineError>{error}</InlineError>
      {sent && (
        <div className="text-[13px] text-ink-2">
          Withdrawal sent. TXID <span className="font-semibold text-ink">{shortId(sent, 8)}</span>
        </div>
      )}
    </SidePanel>
  );
}
