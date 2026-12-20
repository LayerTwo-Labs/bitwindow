'use client';

import { ConnectError } from '@connectrpc/connect';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import Link from 'next/link';
import { useSearchParams } from 'next/navigation';
import { useEffect, useMemo, useState } from 'react';
import { CpfpDialog } from '@/components/cpfp-dialog';
import { GetCoinsButton, useGetCoins } from '@/components/faucet';
import { TransactionNoteDialog } from '@/components/transaction-note';
import { type TxRow, TxTable } from '@/components/tx-table';
import {
  AmountBlock,
  Button,
  Card,
  copyText,
  DetailGroup,
  DetailLine,
  DotsMenu,
  FieldLabel,
  InlineError,
  SidePanel,
  Stat,
  StatusChip,
  TextInput,
} from '@/components/ui';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { bumpFeeChoices, canAccelerate, signsAlone } from '@/lib/cpfp';
import {
  formatCoin,
  formatDateTime,
  formatSignedCoin,
  formatSubunits,
  groupThousands,
  shortAddress,
  shortId,
  timeAgo,
} from '@/lib/format';
import { canBumpFee, type L1Tx, txStatus, txTitle } from '@/lib/l1';
import { noteMenuLabel, useL1History } from '@/lib/labels';
import { usePhone } from '@/lib/phone';
import { keys, useBalance, useNetwork, useSidechains, useUtxos, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import type { Ticker } from '@/lib/ticker';

export function errorText(err: unknown): string {
  return ConnectError.from(err).rawMessage;
}

/** The address cell of a history row: a short address, with the label where it has one. */
export function historyAddressText(tx: L1Tx): string {
  if (!tx.address) {
    return '';
  }
  const address = shortAddress(tx.address);
  return tx.label ? `${address} (${tx.label})` : address;
}

export function L1Overview() {
  const network = useNetwork();
  const txs = useL1History();
  const walletId = txs.walletId;
  const sidechains = useSidechains();
  const params = useSearchParams();
  const [selected, setSelected] = useState<string | null>(() => params.get('tx'));
  const phone = usePhone();
  const [cpfpTxid, setCpfpTxid] = useState<string | null>(null);
  const [noteTx, setNoteTx] = useState<{ tx: L1Tx; walletId: string } | null>(null);
  const [accelerated, setAccelerated] = useState<{ parent: string; child: string } | null>(null);
  const wallets = useWallets();
  const walletSigns = signsAlone(wallets.data?.wallets.find((w) => w.id === wallets.data?.activeWalletId));
  const ticker = network.ticker;

  const rows: TxRow[] = useMemo(
    () =>
      (txs.data ?? []).map((tx) => {
        const status = txStatus(tx);
        return {
          txid: tx.txid,
          title: txTitle(tx, sidechains.chainName),
          tone: status.tone,
          status: status.label,
          statusDetail: status.detail,
          address: tx.address,
          addressText:
            tx.depositSlot !== null ? `${sidechains.chainName(tx.depositSlot)} · slot ${tx.depositSlot}` : historyAddressText(tx),
          time: tx.time,
          netSats: tx.netSats,
          search: `${tx.label} ${tx.note}`,
          notes: { label: tx.label, note: tx.note },
          menu: [
            ...(walletId !== undefined ? [{ label: noteMenuLabel(tx.note), onSelect: () => setNoteTx({ tx, walletId }) }] : []),
            ...(canAccelerate(tx, walletSigns) ? [{ label: 'Accelerate (CPFP)', onSelect: () => setCpfpTxid(tx.txid) }] : []),
          ],
        };
      }),
    [txs.data, walletId, sidechains, walletSigns],
  );
  const selectedTx = txs.data?.find((tx) => tx.txid === selected) ?? null;

  return (
    <>
      <L1Strip txs={txs.data} txsError={txs.error ? errorText(txs.error) : null} ticker={ticker} />
      <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
        <div className={phone && selectedTx ? 'hidden' : 'contents'}>
          <TxTable
            rows={rows}
            unit={ticker.symbol}
            loading={txs.isPending}
            error={txs.error ? errorText(txs.error) : null}
            warning={txs.labelsError ? `Could not read the notes and labels: ${errorText(txs.labelsError)}` : null}
            selected={selectedTx ? selected : null}
            onSelect={setSelected}
            csvName="bitwindow-l1-transactions.csv"
          />
        </div>
        {selectedTx && (
          <L1Panel
            key={selectedTx.txid}
            tx={selectedTx}
            ticker={ticker}
            title={txTitle(selectedTx, sidechains.chainName)}
            walletSigns={walletSigns}
            acceleratedBy={accelerated?.parent === selectedTx.txid ? accelerated.child : null}
            onAccelerate={() => setCpfpTxid(selectedTx.txid)}
            onNote={walletId !== undefined ? () => setNoteTx({ tx: selectedTx, walletId }) : null}
            onClose={() => setSelected(null)}
          />
        )}
      </div>
      {noteTx && (
        <TransactionNoteDialog
          txid={noteTx.tx.txid}
          note={noteTx.tx.note}
          walletId={noteTx.walletId}
          onClose={() => setNoteTx(null)}
        />
      )}
      {cpfpTxid && (
        <CpfpDialog
          txid={cpfpTxid}
          ticker={ticker}
          onClose={() => setCpfpTxid(null)}
          onAccelerated={(child) => {
            setAccelerated({ parent: cpfpTxid, child });
            setSelected(cpfpTxid);
            setCpfpTxid(null);
          }}
        />
      )}
    </>
  );
}

function L1Strip({ txs, txsError, ticker }: { txs?: L1Tx[]; txsError: string | null; ticker: Ticker }) {
  const balance = useBalance();
  const utxos = useUtxos();
  const wallet = useClient(WalletManagerService);
  const [since] = useState(() => BigInt(Math.floor(Date.now() / 1000) - 30 * 86400));
  const deposits = useQuery({
    queryKey: [...keys.depositTotals, since.toString()],
    queryFn: () => wallet.getSidechainDepositTotals({ sinceUnix: since }),
  });
  const [now] = useState(() => new Date());
  const coins = useGetCoins();

  const b = balance.data?.balance;
  const balanceError = balance.data?.error;
  const lifetimeFees = txs?.filter((tx) => tx.netSats < 0n).reduce((sum, tx) => sum + tx.feeSats, 0n) ?? 0n;
  const addresses = new Set((utxos.data ?? []).map((u) => u.address)).size;
  const newest = txs?.[0];
  const money = (sats: number | bigint) => formatCoin(sats);

  return (
    <Card className="flex shrink-0 flex-wrap items-center gap-x-8 gap-y-4 px-4 py-[14px]">
      <AmountBlock
        className="w-full sm:w-[361px]"
        label="Balance"
        amount={balanceError ? '-' : b ? formatCoin(b.confirmedSats, ticker.symbol) : '…'}
        subunits={b && !balanceError ? formatSubunits(b.confirmedSats, ticker.subunit) : undefined}
      />
      <div className="flex min-w-0 flex-1 basis-full flex-wrap items-center gap-x-8 gap-y-2 sm:basis-0">
        <Stat label="Unconfirmed" value={balanceError ? '-' : money(b?.unconfirmedSats ?? 0)} loading={!b && !balanceError} />
        <Stat label="Lifetime fees" value={txsError ? '-' : money(lifetimeFees)} loading={!txs && !txsError} />
        <Stat
          label="UTXOs"
          value={utxos.error ? '-' : `${utxos.data?.length ?? 0} on ${addresses} address${addresses === 1 ? '' : 'es'}`}
          loading={utxos.isPending}
        />
        <Stat
          label="Sidechain deposits, 30 days"
          value={deposits.error ? '-' : money(deposits.data?.recentSats ?? 0n)}
          loading={deposits.isPending}
        />
        <Stat
          label="Last activity"
          value={txsError ? '-' : newest ? timeAgo(newest.time, now) : 'None'}
          loading={!txs && !txsError}
        />
      </div>
      <div className="flex shrink-0 gap-2">
        <Link href="/send" className="inline-flex h-9 w-[104px] items-center justify-center rounded-control bg-accent text-[14px] font-semibold text-surface hover:bg-accent/90">
          Send
        </Link>
        <Link href="/receive" className="inline-flex h-9 w-[104px] items-center justify-center rounded-control bg-sunken text-[14px] font-semibold hover:bg-sunken/90">
          Receive
        </Link>
        <GetCoinsButton coins={coins} />
      </div>
      {coins.error && (
        <div className="-mt-2 basis-full">
          <InlineError>{coins.error}</InlineError>
        </div>
      )}
    </Card>
  );
}

function L1Panel({
  tx,
  ticker,
  title,
  walletSigns,
  acceleratedBy,
  onAccelerate,
  onNote,
  onClose,
}: {
  tx: L1Tx;
  ticker: Ticker;
  title: string;
  walletSigns: boolean;
  acceleratedBy: string | null;
  onAccelerate: () => void;
  onNote: (() => void) | null;
  onClose: () => void;
}) {
  const wallet = useClient(WalletManagerService);
  const [bumpOffersAccelerate, setBumpOffersAccelerate] = useState(false);
  const bump = canBumpFee(tx);
  const accelerate = !bump && canAccelerate(tx, walletSigns);
  const details = useQuery({
    queryKey: [...keys.l1, 'details', tx.txid, tx.confirmations],
    queryFn: () => wallet.getTransactionDetails({ txid: tx.txid }),
  });
  const status = txStatus(tx);
  const chip =
    status.label === 'Unconfirmed'
      ? 'Unconfirmed · 0 of 1 confirmation'
      : status.detail
        ? `${status.label} · ${status.detail}`
        : status.label;
  const d = details.data;
  const abs = tx.netSats < 0n ? -tx.netSats : tx.netSats;

  return (
    <SidePanel
      title={title}
      onClose={onClose}
      actions={
        <DotsMenu
          label="Transaction menu"
          items={[
            { label: 'Copy TXID', onSelect: () => void copyText(tx.txid) },
            ...(tx.address ? [{ label: 'Copy address', onSelect: () => void copyText(tx.address) }] : []),
            ...(onNote ? [{ label: noteMenuLabel(tx.note), onSelect: onNote }] : []),
            ...((bump && canAccelerate(tx, walletSigns)) || (bump && bumpOffersAccelerate)
              ? [{ label: 'Accelerate (CPFP)', onSelect: onAccelerate }]
              : []),
          ]}
        />
      }
    >
      <div className="flex flex-col gap-3">
        <AmountBlock
          amount={formatSignedCoin(tx.netSats, ticker.symbol)}
          subunits={formatSubunits(abs, ticker.subunit)}
          amountClassName={tx.netSats > 0n ? 'text-positive' : undefined}
        />
        <StatusChip tone={status.tone} label={chip} />
        {tx.warning && <div className="text-[13px] text-accent">{tx.warning}</div>}
        {acceleratedBy && (
          <div className="text-[13px] text-ink-2">
            Accelerated! Child txid: <span className="font-semibold break-all text-ink">{acceleratedBy}</span>
          </div>
        )}
      </div>
      {bump && <BumpFee txid={tx.txid} ticker={ticker} onAccelerate={onAccelerate} onOffersAccelerate={setBumpOffersAccelerate} />}
      {accelerate && (
        <Button className="w-full" onClick={onAccelerate}>
          Accelerate (CPFP)
        </Button>
      )}
      <DetailGroup title="Details">
        <DetailLine label="Date" value={formatDateTime(tx.time)} />
        {tx.address && <DetailLine label={tx.netSats > 0n ? 'Address' : 'To'} value={shortAddress(tx.address)} title={tx.address} />}
        <DetailLine label="TXID" value={shortId(tx.txid)} title={tx.txid} />
        {details.error ? (
          <InlineError>{errorText(details.error)}</InlineError>
        ) : (
          <>
            {(d?.hasFee ?? tx.feeSats > 0n) && (
              <DetailLine label="Fee" value={d ? formatCoin(d.feeSats, ticker.symbol) : '…'} />
            )}
            {d?.hasFee && <DetailLine label="Fee rate" value={`${d.feeRateSatVb.toFixed(1)} ${ticker.subunitSingular}/vB`} />}
            <DetailLine label="Size" value={d ? `${groupThousands(d.vsizeVbytes)} vB` : '…'} />
            {tx.confirmations > 0 && tx.blockHeight > 0 && <DetailLine label="Block" value={groupThousands(tx.blockHeight)} />}
          </>
        )}
      </DetailGroup>
      {(tx.note || tx.label) && (
        <DetailGroup title="Note">
          {tx.note && <DetailLine label="Note" value={tx.note} />}
          {tx.label && <DetailLine label="Address label" value={tx.label} />}
        </DetailGroup>
      )}
    </SidePanel>
  );
}

function BumpFee({
  txid,
  ticker,
  onAccelerate,
  onOffersAccelerate,
}: {
  txid: string;
  ticker: Ticker;
  onAccelerate: () => void;
  onOffersAccelerate: (offered: boolean) => void;
}) {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const [open, setOpen] = useState(false);
  const [rate, setRate] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const typed = rate.trim() === '' ? 0n : /^\d+$/.test(rate.trim()) ? BigInt(rate.trim()) : null;
  const preview = useQuery({
    queryKey: [...keys.l1, 'bump', txid, typed?.toString() ?? 'bad'],
    queryFn: () => wallet.previewBumpFee({ txid, newFeeRate: typed ?? 0n }),
    enabled: open && typed !== null,
  });
  const plan = preview.data?.plan;
  const unit = `${ticker.subunitSingular}/vB`;
  const choices = preview.data ? bumpFeeChoices(preview.data) : null;
  const acceleratesInstead = !!choices?.showAccelerate && !choices.showReplace;
  const menuOffersAccelerate = !!choices?.showAccelerate && choices.showReplace;
  useEffect(() => onOffersAccelerate(menuOffersAccelerate), [menuOffersAccelerate, onOffersAccelerate]);

  if (!open) {
    return (
      <Button className="w-full" onClick={() => setOpen(true)}>
        Bump fee
      </Button>
    );
  }

  const confirm = async () => {
    if (!plan || typed === null) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await wallet.bumpFee({ txid, newFeeRate: typed });
      await queryClient.invalidateQueries({ queryKey: keys.l1 });
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="flex flex-col gap-3">
      <div>
        <FieldLabel htmlFor="bump-rate">New fee rate ({unit})</FieldLabel>
        <TextInput
          id="bump-rate"
          inputMode="numeric"
          value={rate}
          placeholder={preview.data ? `${preview.data.suggestedFeeRate}` : ''}
          onChange={(e) => setRate(e.target.value)}
        />
      </div>
      {typed === null && <InlineError>Type a whole fee rate of 1 {unit} or more.</InlineError>}
      {preview.error && <InlineError>{errorText(preview.error)}</InlineError>}
      {preview.data && !plan && <InlineError>{choices?.reason || 'The wallet cannot replace this transaction.'}</InlineError>}
      {plan && (
        <DetailGroup>
          <DetailLine label="Old fee" value={formatCoin(plan.oldFeeSats)} />
          <DetailLine label="New fee" value={formatCoin(plan.newFeeSats)} />
          <DetailLine label="New fee rate" value={`${plan.newFeeRateSatVb.toFixed(1)} ${unit}`} />
          {plan.reducesPayment && <DetailLine label="Paid from" value="The recipient's amount" />}
        </DetailGroup>
      )}
      {acceleratesInstead ? (
        <Button className="w-full" onClick={onAccelerate}>
          Accelerate (CPFP)
        </Button>
      ) : (
        <Button className="w-full" busy={busy} disabled={!plan} onClick={confirm}>
            Bump fee
          </Button>
      )}
      <InlineError>{error}</InlineError>
    </div>
  );
}
