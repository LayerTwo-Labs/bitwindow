'use client';

import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { AmountField, FieldRow } from '@/components/modern/field';
import { Panel } from '@/components/modern/page';
import { Button, Done, FactRow, FormError, SumRow, ValueRow } from '@/components/modern/parts';
import { Qr } from '@/components/modern/qr';
import { ReceiptButtons } from '@/components/modern/receipt';
import { copyText } from '@/components/ui';
import type { WithdrawFee } from '@/lib/chain-api';
import { coinInputText, formatCoin, formatSubunits, parseCoin, shortId } from '@/lib/format';
import type { Ticker } from '@/lib/ticker';

/** The address of the sidechain wallet as a QR code, with a button for a new one. */
export function ReceivePanel({
  title,
  address,
  error,
  loading,
  onNew,
  onClose,
}: {
  title: string;
  /** Null while it loads or when it failed. */
  address: string | null;
  error: string | null;
  loading: boolean;
  onNew: () => void;
  onClose: () => void;
}) {
  return (
    <Panel
      title="Receive"
      onClose={onClose}
      footer={
        <ReceiptButtons>
          <Button label="Copy" onClick={address === null ? null : () => void copyText(address)} />
          <Button label="New Address" secondary loading={loading} onClick={onNew} />
        </ReceiptButtons>
      }
    >
      <Qr data={address} address={address ?? ''} error={error} onCopy={address === null ? undefined : () => void copyText(address)} />
      {address !== null && error && <FormError error={error} />}
      <div className="line-clamp-3 text-center text-[14px] leading-[1.25] text-ink-2">{`Send only ${title} coins to this address.`}</div>
    </Panel>
  );
}

/** The most that a send can pay from available, and the fee that the wallet knows before it sends. */
export function sendLimits(available: bigint, fee: WithdrawFee): { maxSats: bigint; feeSats: bigint } {
  const feeSats = fee.kind === 'fixed' ? fee.sats : 0n;
  const reserve = fee.kind === 'rate' ? fee.reserveSats : 0n;
  const max = available - feeSats - reserve;
  return { maxSats: max > 0n ? max : 0n, feeSats };
}

/** Sends coins to an address on the same sidechain. */
export function SendPanel({
  title,
  available,
  fee,
  ticker,
  onSend,
  onClose,
}: {
  title: string;
  available: bigint | null;
  fee: WithdrawFee;
  ticker: Ticker;
  /** Sends the coins and gives the txid. */
  onSend: (to: string, amountSats: bigint) => Promise<string>;
  onClose: () => void;
}) {
  const [address, setAddress] = useState('');
  const [amount, setAmount] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [sent, setSent] = useState<{ sats: bigint; address: string; txid: string } | null>(null);
  const sats = parseCoin(amount);
  const limits = available === null ? null : sendLimits(available, fee);
  const overBalance = limits !== null && sats !== null && sats > limits.maxSats;
  const after =
    available === null || limits === null || sats === null || sats === 0n || overBalance ? null : available - sats - limits.feeSats;
  const to = address.trim();
  const send = async () => {
    if (sats === null || after === null || to === '') {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      setSent({ sats, address: to, txid: await onSend(to, sats) });
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };
  if (sent) {
    return (
      <Panel title="" onClose={onClose} footer={<Button label="Done" onClick={onClose} />}>
        <Done title={`Sent ${formatCoin(sent.sats, ticker.symbol)} to`} address={sent.address}>
          <ValueRow label="TXID" value={shortId(sent.txid)} title={sent.txid} onClick={() => void copyText(sent.txid)} />
        </Done>
      </Panel>
    );
  }
  return (
    <Panel
      title="Send"
      onClose={onClose}
      busy={busy}
      footer={
        <>
          <SumRow
            label={fee.kind === 'rate' ? 'Balance Before the Fee' : 'Balance After'}
            value={after === null ? '—' : formatCoin(after, ticker.symbol)}
          />
          <div className="h-3" />
          <FormError error={error} />
          {overBalance && limits && <FormError error={`You can send ${formatCoin(limits.maxSats, ticker.symbol)} at most.`} />}
          <Button label="Send" loading={busy} onClick={after !== null && to !== '' ? () => void send() : null} />
        </>
      }
    >
      <AmountField
        value={amount}
        onChange={setAmount}
        unit={ticker.symbol}
        other={formatSubunits(sats ?? 0n, ticker.subunit)}
        onMax={limits === null ? null : () => setAmount(coinInputText(limits.maxSats))}
      />
      <FieldRow icon="arrowUp" label="To" placeholder={`Enter a ${title} address`} value={address} onChange={setAddress} />
      <FactRow
        icon="clock"
        title="Fee"
        subtitle={fee.kind === 'rate' ? `${fee.satPerByte} sat/byte` : formatCoin(fee.sats, ticker.symbol)}
      />
    </Panel>
  );
}
