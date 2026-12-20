'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { QrCode } from '@/components/receive';
import { AmountBlock, Button, copyText, DetailGroup, DetailLine, FieldLabel, InlineError, MaxButton, SidePanel, TextInput } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import type { ChainApi } from '@/lib/chain-api';
import { coinInputText, formatCoin, formatSubunits, parseCoin, shortId } from '@/lib/format';
import { keys } from '@/lib/queries';
import type { Ticker } from '@/lib/ticker';

/** Makes a new address of the sidechain wallet, and shows it with its QR code. */
export function ReceivePanel({ name, title, api, onClose }: { name: string; title: string; api: ChainApi; onClose: () => void }) {
  const queryClient = useQueryClient();
  const walletPassword = useWalletPassword('receive-password', true);
  const [address, setAddress] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const create = async () => {
    const options = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      setAddress(await api.newAddress(options));
      await queryClient.invalidateQueries({ queryKey: [...keys.chain(name), 'addresses'] });
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };
  return (
    <SidePanel title={`Receive on ${title}`} onClose={onClose}>
      {address && (
        <div className="flex flex-col items-center gap-3">
          <div className="rounded-control bg-white p-3 text-black">
            <QrCode text={address} size={176} />
          </div>
          <p className="w-full text-center font-mono text-[13px] break-all">
            {address}
          </p>
          <Button variant="secondary" className="w-full" onClick={() => void copyText(address)}>
            Copy address
          </Button>
        </div>
      )}
      {walletPassword.field}
      <Button className="w-full" busy={busy} onClick={create}>
        {address ? 'New address' : 'Get address'}
      </Button>
      <InlineError>{error}</InlineError>
    </SidePanel>
  );
}

/** Sends coins to an address on the same sidechain. */
export function SendPanel({
  name,
  title,
  api,
  available,
  ticker,
  onClose,
}: {
  name: string;
  title: string;
  api: ChainApi;
  available: bigint | null;
  ticker: Ticker;
  onClose: () => void;
}) {
  const queryClient = useQueryClient();
  const walletPassword = useWalletPassword('send-password');
  const [address, setAddress] = useState('');
  const [amount, setAmount] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [sent, setSent] = useState<string | null>(null);
  const sats = parseCoin(amount);
  const invalid = amount.trim() !== '' && (sats === null || sats <= 0n);
  const feeReserve = api.withdrawFee.kind === 'rate' ? api.withdrawFee.reserveSats : 0n;
  const spendable = available === null ? null : available > feeReserve ? available - feeReserve : 0n;
  const tooMuch = spendable !== null && sats !== null && sats > spendable;
  const send = async () => {
    if (sats === null || sats <= 0n || !address.trim() || !api.transfer) {
      return;
    }
    const options = walletPassword.take();
    setBusy(true);
    setError(null);
    setSent(null);
    try {
      setSent(await api.transfer({ address: address.trim(), amountSats: sats }, options));
      setAddress('');
      setAmount('');
      await queryClient.invalidateQueries({ queryKey: keys.chain(name) });
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };
  return (
    <SidePanel title={`Send on ${title}`} onClose={onClose}>
      <div>
        <FieldLabel htmlFor="send-address">Pay to</FieldLabel>
        <TextInput
          id="send-address"
          placeholder={`${title} address`}
          autoComplete="off"
          value={address}
          onChange={(e) => setAddress(e.target.value)}
        />
      </div>
      <div>
        <FieldLabel htmlFor="send-amount">Amount ({ticker.symbol})</FieldLabel>
        <TextInput
          id="send-amount"
          inputMode="decimal"
          placeholder="0.00"
          value={amount}
          onChange={(e) => setAmount(e.target.value)}
          trailing={<MaxButton onClick={() => spendable !== null && setAmount(coinInputText(spendable))} />}
        />
      </div>
      {invalid && <InlineError>Type an amount above 0.</InlineError>}
      {tooMuch && <InlineError>{`The amount and the network fee are more than the ${title} balance.`}</InlineError>}
      <AmountBlock label="You send" amount={formatCoin(sats ?? 0n, ticker.symbol)} subunits={formatSubunits(sats ?? 0n, ticker.subunit)} />
      <DetailGroup>
        <DetailLine label="Network fee" value="Node default" />
        <DetailLine label={`${title} balance`} value={available !== null ? formatCoin(available) : '-'} />
      </DetailGroup>
      {walletPassword.field}
      <Button className="w-full" busy={busy} disabled={!address.trim() || sats === null || sats <= 0n || tooMuch} onClick={send}>
        Send
      </Button>
      <InlineError>{error}</InlineError>
      {sent && (
        <div className="text-[13px] text-ink-2">
          Sent. TXID <span className="font-semibold text-ink">{shortId(sent, 8)}</span>
        </div>
      )}
    </SidePanel>
  );
}
