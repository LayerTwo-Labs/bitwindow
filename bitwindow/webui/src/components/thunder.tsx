'use client';

import { useQueries, useQuery, useQueryClient } from '@tanstack/react-query';
import { useMemo, useState } from 'react';
import { ExplorerService, Kind } from '@/gen/explorer/v1/explorer_pb';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { BookIcon, CaretDownIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { useWalletPassword } from '@/components/wallet-password';
import { feeTargetLabel, feeTargets, formatRate, useFeeRate } from '@/components/send';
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
  Menu,
  SidePanel,
  Stat,
  TextInput,
  copyText,
} from '@/components/ui';
import { depositFeeSats } from '@/lib/deposit';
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
import { keys, useBalance, useNetwork, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { parsePendingBundle, thunderFeeSats, withdrawMainFeeSats } from '@/lib/thunder';
import type { Ticker } from '@/lib/ticker';

const chain = 'thunder';

type Panel = { kind: 'deposit' } | { kind: 'withdraw' } | { kind: 'tx'; txid: string } | null;

type ThunderRow = TxRow & { kind: 'deposit' | 'withdrawal' | 'in' | 'out'; confirmations: number | null; feeSats: bigint };

function useThunder() {
  const thunder = useClient(ThunderService);
  const explorer = useClient(ExplorerService);
  const wallet = useClient(WalletManagerService);
  const balance = useQuery({ queryKey: [...keys.thunder, 'balance'], queryFn: () => thunder.getBalance({}) });
  const height = useQuery({ queryKey: [...keys.thunder, 'height'], queryFn: () => thunder.getBlockCount({}) });
  const overview = useQuery({ queryKey: [...keys.thunder, 'overview'], queryFn: () => explorer.getOverview({ chain }) });
  const bundle = useQuery({
    queryKey: [...keys.thunder, 'bundle'],
    queryFn: async () => parsePendingBundle((await thunder.getPendingWithdrawalBundle({})).bundleJson),
  });
  const txs = useQuery({ queryKey: [...keys.thunder, 'txs'], queryFn: () => thunder.listWalletTransactions({}) });
  const slot = overview.data?.treasury?.slot ?? null;
  const deposits = useQuery({
    queryKey: [...keys.thunder, 'deposits', slot],
    queryFn: async () => (await wallet.listSidechainDeposits({ slot: slot ?? 0 })).deposits,
    enabled: slot !== null,
  });
  return { balance, height, overview, bundle, txs, slot, deposits };
}

export function ThunderOverview() {
  const network = useNetwork();
  const ticker = network.ticker;
  const data = useThunder();
  const explorer = useClient(ExplorerService);
  const [panel, setPanel] = useState<Panel>(null);
  const [now] = useState(() => new Date());

  const txList = useMemo(() => data.txs.data?.transactions ?? [], [data.txs.data]);
  const lookups = useQueries({
    queries: txList.map((tx) => ({
      queryKey: [...keys.thunder, 'tx', tx.txid, tx.confirmed],
      queryFn: async () => {
        try {
          return (await explorer.getTransaction({ chain, txid: tx.txid })).transaction ?? null;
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

  const depositByTxid = useMemo(() => new Map((data.deposits.data ?? []).map((d) => [d.txid, d])), [data.deposits.data]);
  const tip = data.txs.data?.tipHeight ?? 0;

  const rows: ThunderRow[] = txList.map((tx, i) => {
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
        (withdrawal ? outputs.find((o) => o.mainAddress)?.mainAddress : undefined) ??
        outputs[0]?.address ??
        '';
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
  });
  rows.sort((a, b) => (b.time?.getTime() ?? Infinity) - (a.time?.getTime() ?? Infinity));

  const selected = panel?.kind === 'tx' ? rows.find((r) => r.txid === panel.txid) ?? null : null;
  const newest = rows.find((r) => r.time);
  const since = now.getTime() - 30 * 86400_000;
  const recentDeposits = (data.deposits.data ?? [])
    .filter((d) => !d.droppedAt && new Date(d.createdAt).getTime() >= since)
    .reduce((sum, d) => sum + d.amountSats, 0n);

  return (
    <>
      <Card className="flex shrink-0 flex-wrap items-center gap-x-8 gap-y-4 px-4 py-[14px]">
        <AmountBlock
          className="w-full sm:w-[361px]"
          label="In Thunder"
          amount={data.balance.error ? '-' : data.balance.data ? formatCoin(data.balance.data.totalSats, ticker.symbol) : '…'}
          subunits={data.balance.data ? formatSubunits(data.balance.data.totalSats, ticker.subunit) : undefined}
        />
        <div className="flex min-w-0 flex-1 basis-full flex-wrap items-center gap-x-8 gap-y-2 sm:basis-0">
          <Stat label="Slot" value={data.overview.error ? '-' : `${data.slot ?? '-'}`} loading={data.overview.isPending} />
          <Stat
            label="Block"
            value={data.height.error ? '-' : groupThousands(data.height.data?.count ?? 0n)}
            loading={data.height.isPending}
          />
          <Stat
            label="Pending withdrawals"
            value={data.bundle.error ? '-' : formatCoin(data.bundle.data?.totalSats ?? 0n)}
            loading={data.bundle.isPending}
          />
          <Stat
            label="Deposits, 30 days"
            value={data.deposits.error || data.overview.error ? '-' : formatCoin(recentDeposits)}
            loading={data.deposits.isPending && !data.overview.error}
          />
          <Stat
            label="Last activity"
            value={data.txs.error ? '-' : newest?.time ? timeAgo(newest.time, now) : 'None'}
            loading={data.txs.isPending}
          />
        </div>
        <div className="flex shrink-0 gap-2">
          <Button className="w-[104px]" onClick={() => setPanel({ kind: 'deposit' })}>
            Deposit
          </Button>
          <Button variant="secondary" className="w-[104px]" onClick={() => setPanel({ kind: 'withdraw' })}>
            Withdraw
          </Button>
        </div>
      </Card>
      {(data.balance.error || data.overview.error) && (
        <InlineError>{errorText(data.balance.error ?? data.overview.error)}</InlineError>
      )}
      <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
        <TxTable
          rows={rows}
          unit={ticker.symbol}
          loading={data.txs.isPending}
          error={data.txs.error ? errorText(data.txs.error) : null}
          selected={selected?.txid ?? null}
          onSelect={(txid) => setPanel(txid ? { kind: 'tx', txid } : null)}
          csvName="bitwindow-thunder-transactions.csv"
        />
        {panel?.kind === 'deposit' && (
          <DepositPanel slot={data.slot} ticker={ticker} onClose={() => setPanel(null)} />
        )}
        {panel?.kind === 'withdraw' && (
          <WithdrawPanel available={data.balance.data?.availableSats ?? null} ticker={ticker} onClose={() => setPanel(null)} />
        )}
        {selected && <ThunderTxPanel row={selected} ticker={ticker} onClose={() => setPanel(null)} />}
      </div>
    </>
  );
}

function ThunderTxPanel({ row, ticker, onClose }: { row: ThunderRow; ticker: Ticker; onClose: () => void }) {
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
        {row.address && <DetailLine label={row.kind === 'withdrawal' ? 'L1 address' : 'Address'} value={shortAddress(row.address, 10, 6)} title={row.address} />}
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

function DepositPanel({ slot, ticker, onClose }: { slot: number | null; ticker: Ticker; onClose: () => void }) {
  const thunder = useClient(ThunderService);
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const balance = useBalance();
  const wallets = useWallets();
  const [amount, setAmount] = useState('');
  const [target, setTarget] = useState(1);
  const [busy, setBusy] = useState(false);
  const walletPassword = useWalletPassword('deposit-password');
  const [error, setError] = useState<string | null>(null);
  const [sent, setSent] = useState<string | null>(null);
  const fee = useFeeRate(target);
  const feeSats = depositFeeSats(fee.rate);
  const sats = parseCoin(amount);
  const l1 = balance.data?.balance ? BigInt(Math.round(balance.data.balance.confirmedSats)) : null;
  const total = (sats ?? 0n) + feeSats;
  const walletName = wallets.data?.wallets.find((w) => w.id === wallets.data?.activeWalletId)?.name ?? '';
  const invalid = amount.trim() !== '' && (sats === null || sats <= 0n);
  const tooMuch = l1 !== null && sats !== null && total > l1;

  const deposit = async () => {
    if (slot === null || sats === null || sats <= 0n) {
      return;
    }
    const passwordOptions = walletPassword.take();
    setBusy(true);
    setError(null);
    setSent(null);
    try {
      const { address } = await thunder.getNewAddress({});
      const res = await wallet.createDeposit({ slot, walletId: '', destination: address, amountSats: sats, feeSats }, passwordOptions);
      setSent(res.txid);
      setAmount('');
      await queryClient.invalidateQueries({ queryKey: keys.l1 });
      await queryClient.invalidateQueries({ queryKey: keys.thunder });
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <SidePanel title="Deposit to Thunder" onClose={onClose}>
      <div>
        <FieldLabel htmlFor="deposit-amount">Amount ({ticker.symbol})</FieldLabel>
        <TextInput
          id="deposit-amount"
          inputMode="decimal"
          value={amount}
          onChange={(e) => setAmount(e.target.value)}
          trailing={
            <MaxButton
              onClick={() => l1 !== null && setAmount(coinInputText(l1 - feeSats > 0n ? l1 - feeSats : 0n))}
            />
          }
        />
      </div>
      {invalid && <InlineError>Type an amount above 0.</InlineError>}
      {tooMuch && <InlineError>The amount and the fee are more than the L1 balance.</InlineError>}
      <AmountBlock label="You deposit" amount={formatCoin(total, ticker.symbol)} subunits={formatSubunits(total, ticker.subunit)} />
      <DetailGroup>
        <DetailLine label="From" value={walletName ? `L1 · ${walletName}` : 'L1'} />
        <DetailLine label="To" value={slot !== null ? `Thunder · slot ${slot}` : 'Thunder'} />
        <DetailLine label="Pay from" value="Any UTXO" />
        <DetailLine
          label="Fee"
          value={
            <Menu
              className="inline-block"
              items={feeTargets.map((t) => ({ label: feeTargetLabel(t), checked: t === target, onSelect: () => setTarget(t) }))}
              trigger={(toggle) => (
                <button type="button" onClick={toggle} className="inline-flex items-center gap-1 font-semibold">
                  {fee.isPending ? '…' : `${fee.estimated ? 'Estimate' : 'Minimum'} · ${formatRate(fee.rate)} ${ticker.subunitSingular}/vB`}
                  <CaretDownIcon size={10} className="text-ink-2" />
                </button>
              )}
            />
          }
        />
        <DetailLine label="Fee amount" value={formatCoin(feeSats)} />
        <DetailLine label="L1 balance after" value={l1 !== null ? formatCoin(l1 - total) : '-'} />
      </DetailGroup>
      {fee.error && <InlineError>{errorText(fee.error)}</InlineError>}
      {slot === null && <InlineError>The Thunder slot is not known yet.</InlineError>}
      {walletPassword.field}
      <Button className="w-full" busy={busy} disabled={slot === null || sats === null || sats <= 0n || tooMuch} onClick={deposit}>
        Deposit
      </Button>
      <InlineError>{error}</InlineError>
      {sent && (
        <div className="text-[13px] text-ink-2">
          Deposit sent. TXID <span className="font-semibold text-ink">{shortId(sent, 8)}</span>
        </div>
      )}
    </SidePanel>
  );
}

function WithdrawPanel({ available, ticker, onClose }: { available: bigint | null; ticker: Ticker; onClose: () => void }) {
  const thunder = useClient(ThunderService);
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const wallets = useWallets();
  const [address, setAddress] = useState('');
  const [amount, setAmount] = useState('');
  const [busy, setBusy] = useState(false);
  const walletPassword = useWalletPassword('withdraw-password');
  const [error, setError] = useState<string | null>(null);
  const [sent, setSent] = useState<string | null>(null);
  const sats = parseCoin(amount);
  const fees = thunderFeeSats + withdrawMainFeeSats;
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
    if (sats === null || sats <= 0n || !address.trim()) {
      return;
    }
    const passwordOptions = walletPassword.take();
    setBusy(true);
    setError(null);
    setSent(null);
    try {
      const res = await thunder.withdraw({
        address: address.trim(),
        amountSats: sats,
        sideFeeSats: thunderFeeSats,
        mainFeeSats: withdrawMainFeeSats,
      }, passwordOptions);
      setSent(res.txid);
      setAmount('');
      await queryClient.invalidateQueries({ queryKey: keys.thunder });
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
      {tooMuch && <InlineError>The amount and the fees are more than the Thunder balance.</InlineError>}
      <AmountBlock
        label="You withdraw"
        amount={formatCoin(sats ?? 0n, ticker.symbol)}
        subunits={formatSubunits(sats ?? 0n, ticker.subunit)}
      />
      <DetailGroup>
        <DetailLine label="From" value={walletName ? `Thunder · ${walletName}` : 'Thunder'} />
        <DetailLine label="Paid out in" value="Next withdrawal bundle" />
        <DetailLine label="Thunder fee" value={formatCoin(thunderFeeSats)} />
        <DetailLine label="Mainchain fee" value={formatCoin(withdrawMainFeeSats)} />
        <DetailLine label="Total fees" value={formatCoin(fees)} />
        <DetailLine label="Thunder balance after" value={after !== null ? formatCoin(after) : '-'} />
      </DetailGroup>
      {walletPassword.field}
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
