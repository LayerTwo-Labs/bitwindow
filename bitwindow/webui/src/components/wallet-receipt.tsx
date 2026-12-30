'use client';

import { useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useState } from 'react';
import { BumpFeePanel, CpfpPanel } from '@/components/bump-fee';
import { errorText } from '@/components/l1-overview';
import type { MenuItem } from '@/components/modern/page';
import { Button, ValueRow } from '@/components/modern/parts';
import { Receipt, ReceiptButtons } from '@/components/modern/receipt';
import { TransactionNoteDialog } from '@/components/transaction-note';
import { TransactionPanel } from '@/components/transaction-panel';
import { TxidRow } from '@/components/txid-row';
import { copyText } from '@/components/ui';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import type { ActivityItem } from '@/lib/activity';
import { useAppRouter } from '@/lib/app-router';
import { bitnamesActivityPath } from '@/lib/bitnames';
import { chainIconName, slotIconName } from '@/lib/chain-icons';
import { canAccelerate, signsAlone } from '@/lib/cpfp';
import { chainHexColor } from '@/lib/drivechain-events';
import { groupThousands, shortId } from '@/lib/format';
import type { L1Tx } from '@/lib/l1';
import { paymentInMode } from '@/lib/mode';
import { moveReceiptNote, moveReceiptSteps } from '@/lib/moves';
import { keys, useNetwork, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { chainOfSlot } from '@/lib/sidechains';
import type { Ticker } from '@/lib/ticker';
import { type Money, useMoney, useMoneyOf } from '@/lib/unit';
import {
  type ActivityEntry,
  abandonedHint,
  canBumpFee,
  notInMempoolHint,
  paidSats,
  transactionPrimary,
  transactionSteps,
} from '@/lib/wallet-activity';

/** What a receipt of the wallet can do. */
export type ReceiptActions = {
  walletSigns: boolean;
  /** Null when the notes cannot be saved. */
  onNote: ((tx: L1Tx) => void) | null;
  onBumpFee: (txid: string) => void;
  onAccelerate: (txid: string) => void;
  onSendAgain: (txid: string) => void;
  /** The Send Again of txid runs. */
  sending: string | null;
  /** The error of the last Send Again, by txid. */
  sendErrors: Map<string, string>;
  onTransaction: (txid: string) => void;
  onBundle: (slot: number) => void;
};

function txMenu(tx: L1Tx, entry: ActivityEntry, actions: ReceiptActions, money: Money): MenuItem[] {
  const primary = transactionPrimary(tx, actions.walletSigns);
  return [
    { label: 'Copy Amount', onSelect: () => void copyText(money.signed(entry.sats)) },
    { label: 'Copy TXID', onSelect: () => void copyText(tx.txid) },
    { label: 'Show Details', onSelect: () => actions.onTransaction(tx.txid) },
    ...(actions.onNote ? [{ label: tx.note ? 'Update Note' : 'Add Note', onSelect: () => actions.onNote?.(tx) }] : []),
    ...(tx.notInMempool && !tx.abandoned && primary !== 'sendAgain'
      ? [{ label: 'Send Again', onSelect: () => actions.onSendAgain(tx.txid) }]
      : []),
    ...(primary !== 'bumpFee' && canBumpFee(tx, actions.walletSigns)
      ? [{ label: 'Bump Fee', onSelect: () => actions.onBumpFee(tx.txid) }]
      : []),
    ...(canAccelerate(tx, actions.walletSigns) ? [{ label: 'Accelerate (CPFP)', onSelect: () => actions.onAccelerate(tx.txid) }] : []),
  ];
}

function txButtons(tx: L1Tx, actions: ReceiptActions) {
  const primary = transactionPrimary(tx, actions.walletSigns);
  return (
    <ReceiptButtons>
      {primary === 'sendAgain' && (
        <Button label="Send Again" loading={actions.sending === tx.txid} onClick={() => actions.onSendAgain(tx.txid)} />
      )}
      {primary === 'bumpFee' && <Button label="Bump Fee" onClick={() => actions.onBumpFee(tx.txid)} />}
      <Button label="View in Explorer" secondary={primary !== null} onClick={() => actions.onTransaction(tx.txid)} />
    </ReceiptButtons>
  );
}

/** The receipt of an L1 transaction. */
function TransactionReceipt({
  entry,
  tx,
  actions,
  onClose,
}: {
  entry: ActivityEntry;
  tx: L1Tx;
  actions: ReceiptActions;
  onClose: () => void;
}) {
  const money = useMoney();
  const net = tx.netSats;
  const incoming = net > 0n;
  const paid = paidSats(net, tx.feeSats);
  const amount = money.coin(paid);
  const feeOnly = net < 0n && -net <= tx.feeSats;
  const address = feeOnly || !tx.address ? null : tx.address;
  const plain = entry.title === 'Sent' || entry.title === 'Received' || entry.title === tx.note;
  const title = !plain
    ? `${entry.title}, ${amount}`
    : feeOnly
      ? `Paid ${amount} in fees`
      : address === null
        ? `${incoming ? 'Received' : 'Sent'} ${amount}`
        : incoming
          ? `Received ${amount} on`
          : `Sent ${amount} to`;
  const hint = tx.abandoned ? abandonedHint : tx.notInMempool ? notInMempoolHint : null;
  const notes = [hint, tx.warning].filter((n): n is string => !!n);
  return (
    <Receipt
      onClose={onClose}
      menu={txMenu(tx, entry, actions, money)}
      icon={entry.slot === null ? (incoming ? 'arrowDown' : 'arrowUp') : slotIconName(entry.slot)}
      accent={entry.slot === null || chainHexColor(chainOfSlot(entry.slot)) === undefined}
      color={entry.slot === null ? undefined : chainHexColor(chainOfSlot(entry.slot))}
      title={title}
      address={address}
      rows={
        <>
          <ValueRow label="Amount" value={money.other(paid)} />
          {feeOnly && tx.address && <ValueRow label="To" value={tx.address} onClick={() => void copyText(tx.address)} />}
          {tx.label && <ValueRow label="Address Label" value={tx.label} />}
          {tx.note && <ValueRow label="Note" value={tx.note} />}
          {tx.feeSats > 0n && <ValueRow label="Fee" value={money.coin(tx.feeSats)} />}
          {tx.confirmations > 0 && <ValueRow label="Block" value={groupThousands(tx.blockHeight)} />}
          <TxidRow txid={tx.txid} />
        </>
      }
      steps={transactionSteps(tx)}
      note={notes.length > 0 ? notes.join('\n\n') : null}
      error={actions.sendErrors.get(tx.txid)}
      buttons={txButtons(tx, actions)}
    />
  );
}

/** The receipt of a deposit or a withdrawal. tx is the L1 transaction of a deposit. */
function MoveReceipt({
  entry,
  move,
  tx,
  ticker,
  actions,
  onClose,
}: {
  entry: ActivityEntry;
  move: ActivityItem;
  tx: L1Tx | null;
  ticker: Ticker;
  actions: ReceiptActions;
  onClose: () => void;
}) {
  const money = useMoneyOf(ticker);
  const deposit = move.kind === 'deposit';
  const amount = money.coin(move.amountSats);
  const bundle = move.withdrawal?.bundleId ?? null;
  const slot = move.slot;
  const chain = slot === null ? '' : chainOfSlot(slot);
  const color = chainHexColor(chain);
  return (
    <Receipt
      onClose={onClose}
      menu={
        tx
          ? txMenu(tx, entry, actions, money)
          : [
              { label: 'Copy Amount', onSelect: () => void copyText(money.signed(entry.sats)) },
              { label: 'Copy TXID', onSelect: () => void copyText(move.txid) },
              ...(move.address ? [{ label: 'Copy Address', onSelect: () => void copyText(move.address ?? '') }] : []),
              ...(move.withdrawal
                ? [{ label: 'Copy Outpoint', onSelect: () => void copyText(move.withdrawal?.outpoint ?? '') }]
                : []),
            ]
      }
      icon={chain ? chainIconName(chain) : 'arrowRightLeft'}
      accent={color === undefined}
      color={color}
      title={`${deposit ? 'Deposit' : 'Withdrawal'} of ${amount}${move.address ? ' to' : ''}`}
      address={move.address}
      rows={
        <>
          <ValueRow label="Amount" value={money.other(move.amountSats)} />
          {deposit ? (
            <ValueRow label="To" value={move.toAccountName ?? `Slot ${slot}`} />
          ) : (
            <ValueRow label="From" value={move.accountName} />
          )}
          {move.feeSats > 0n && (
            <ValueRow label={deposit ? 'Deposit Fee' : 'Sidechain Fee'} value={money.coin(move.feeSats)} />
          )}
          {move.mainchainFeeSats > 0n && (
            <ValueRow label="Mainchain Fee" value={money.coin(move.mainchainFeeSats)} />
          )}
          {move.note && <ValueRow label="Note" value={move.note} />}
          {bundle !== null && slot !== null && (
            <ValueRow label="Bundle" value={shortId(bundle)} onClick={() => actions.onBundle(slot)} />
          )}
          <TxidRow txid={move.txid} layer={deposit ? 'l1' : 'sidechain'} />
        </>
      }
      steps={moveReceiptSteps(move, ticker.name)}
      note={moveReceiptNote(move)}
      error={actions.sendErrors.get(move.txid)}
      buttons={
        tx ? (
          txButtons(tx, actions)
        ) : deposit ? (
          <Button label="View in Explorer" onClick={() => actions.onTransaction(move.txid)} />
        ) : bundle !== null && slot !== null ? (
          <Button label="View the Bundle" onClick={() => actions.onBundle(slot)} />
        ) : undefined
      }
    />
  );
}

/** The receipt of one row of the Activity of the L1 wallet. */
export function EntryReceipt({
  entry,
  ticker,
  actions,
  onClose,
}: {
  entry: ActivityEntry;
  ticker: Ticker;
  actions: ReceiptActions;
  onClose: () => void;
}) {
  if (entry.move) {
    return <MoveReceipt entry={entry} move={entry.move} tx={entry.tx} ticker={ticker} actions={actions} onClose={onClose} />;
  }
  if (entry.tx) {
    return <TransactionReceipt entry={entry} tx={entry.tx} actions={actions} onClose={onClose} />;
  }
  return null;
}

type Step =
  | { kind: 'receipt'; id: string }
  | { kind: 'bump'; txid: string }
  | { kind: 'cpfp'; txid: string }
  | { kind: 'transaction'; txid: string };

/** The panels of the wallet Activity: a receipt, and the bump, CPFP and transaction panels it opens. */
export function useWalletPanels(entries: ActivityEntry[], walletId: string | undefined, initial: string | null = null) {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const router = useAppRouter();
  const { ticker } = useNetwork();
  const wallets = useWallets();
  const walletSigns = paymentInMode('feeBump') && signsAlone(wallets.data?.wallets.find((w) => w.id === wallets.data?.activeWalletId));
  const [steps, setSteps] = useState<Step[]>(() => (initial ? [{ kind: 'receipt', id: initial }] : []));
  const [noteTx, setNoteTx] = useState<{ tx: L1Tx; walletId: string } | null>(null);
  const [sending, setSending] = useState<string | null>(null);
  const [sendErrors, setSendErrors] = useState<Map<string, string>>(new Map());
  const push = (step: Step) => setSteps([...steps, step]);
  const back = () => setSteps(steps.slice(0, -1));
  const close = () => setSteps([]);

  const sendAgain = async (txid: string) => {
    setSending(txid);
    const errors = new Map(sendErrors);
    errors.delete(txid);
    try {
      await wallet.sendAgain({ walletId: walletId ?? '', txid });
      await queryClient.invalidateQueries({ queryKey: keys.l1 });
    } catch (err) {
      errors.set(txid, `Could not send the transaction again: ${errorText(err)}`);
    } finally {
      setSendErrors(errors);
      setSending(null);
    }
  };

  const actions: ReceiptActions = {
    walletSigns,
    onNote: walletId === undefined ? null : (tx) => setNoteTx({ tx, walletId }),
    onBumpFee: (txid) => push({ kind: 'bump', txid }),
    onAccelerate: (txid) => push({ kind: 'cpfp', txid }),
    onSendAgain: (txid) => void sendAgain(txid),
    sending,
    sendErrors,
    onTransaction: (txid) => push({ kind: 'transaction', txid }),
    onBundle: (slot) => router.push(`/sidechains/withdrawal-admin?slot=${slot}`),
  };

  const step = steps[steps.length - 1];
  const onBack = steps.length > 1 ? back : undefined;
  let panel: ReactNode = null;
  if (step?.kind === 'receipt') {
    const entry = entries.find((e) => e.id === step.id);
    panel = entry ? <EntryReceipt entry={entry} ticker={ticker} actions={actions} onClose={close} /> : null;
  } else if (step?.kind === 'bump') {
    panel = (
      <BumpFeePanel
        key={step.txid}
        txid={step.txid}
        ticker={ticker}
        onBack={onBack}
        onAccelerate={() => push({ kind: 'cpfp', txid: step.txid })}
        onDone={close}
        onClose={close}
      />
    );
  } else if (step?.kind === 'cpfp') {
    panel = (
      <CpfpPanel
        key={step.txid}
        txid={step.txid}
        ticker={ticker}
        onBack={onBack}
        onAccelerated={() => (onBack ? back() : close())}
        onClose={close}
      />
    );
  } else if (step?.kind === 'transaction') {
    panel = <TransactionPanel key={step.txid} txid={step.txid} onBack={onBack} onClose={close} />;
  }

  return {
    panel,
    open: (entry: ActivityEntry) => {
      if (entry.bitnames) {
        router.push(bitnamesActivityPath(entry.bitnames));
        return;
      }
      setSteps([{ kind: 'receipt', id: entry.id }]);
    },
    close,
    dialog:
      noteTx && (
        <TransactionNoteDialog
          txid={noteTx.tx.txid}
          note={noteTx.tx.note}
          walletId={noteTx.walletId}
          onClose={() => setNoteTx(null)}
        />
      ),
  };
}
