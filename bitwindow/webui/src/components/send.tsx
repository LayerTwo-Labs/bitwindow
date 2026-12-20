'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import Link from 'next/link';
import { usePathname, useRouter, useSearchParams } from 'next/navigation';
import { useMemo, useState } from 'react';
import { AddressBookButton, SaveToBookDialog } from '@/components/address-book';
import { PayFromDialog } from '@/components/pay-from';
import { CaretDownIcon, CheckIcon, CloseIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { useNotifyTx } from '@/components/notifications';
import {
  AmountBlock,
  Button,
  Card,
  cx,
  DetailGroup,
  DetailLine,
  DotsMenu,
  InlineError,
  MaxButton,
  Menu,
  TextInput,
} from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { sendEntries, useAddressBook } from '@/lib/address-book';
import { coinInputText, formatCoin, formatSubunits, parseCoin, shortId } from '@/lib/format';
import { useExplorer } from '@/lib/core-network';
import { usePhone } from '@/lib/phone';
import { sendInputs, useCoinSelectionStrategy } from '@/lib/coin-selection';
import { keys, useBalance, useFrozenCoins, useNetwork, useUtxos } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { checksPath } from '@/lib/checks';
import { timestampsPath } from '@/lib/timestamps';
import { bip47NotificationDustSats, notificationKeepBack, sendTotals } from '@/lib/send';
import { coinHolds, isHeld, payFromLabel, pickCoins, utxoKey } from '@/lib/utxos';

export function SendReceiveTabs() {
  const path = usePathname();
  return (
    <div className="flex shrink-0 self-start rounded-card bg-sunken p-[3px]">
      {[
        { label: 'Send', href: '/send' },
        { label: 'Receive', href: '/receive' },
        { label: 'Checks', href: checksPath },
        { label: 'Timestamps', href: timestampsPath },
      ].map((tab) => (
        <Link
          key={tab.href}
          href={tab.href}
          className={cx(
            'flex h-[27px] items-center rounded-control px-3 text-[14px]',
            path === tab.href ? 'bg-surface font-semibold text-ink' : 'text-ink-2 hover:text-ink',
          )}
        >
          {tab.label}
        </Link>
      ))}
    </div>
  );
}

export const feeTargets = [1, 3, 6, 24];

export function feeTargetLabel(target: number): string {
  return target === 1 ? 'Next block' : `${target} blocks`;
}

/** The fee rate for a confirmation target. A backend with no estimate gives the 1 sat/vB minimum. */
export function useFeeRate(target: number) {
  const wallet = useClient(WalletManagerService);
  const query = useQuery({
    queryKey: [...keys.l1, 'feeRate', target],
    queryFn: () => wallet.estimateFee({ confTarget: target }),
    staleTime: 30_000,
  });
  const rate = query.data?.satPerVbyte ?? 0;
  return { ...query, rate: rate > 0 ? rate : 1, estimated: rate > 0 };
}

export function formatRate(rate: number): string {
  return Number.isInteger(rate) ? `${rate}` : rate.toFixed(2);
}

type Recipient = { id: number; address: string; amount: string };

let nextId = 1;
const newRecipient = (): Recipient => ({ id: nextId++, address: '', amount: '' });

export function SendPage() {
  const network = useNetwork();
  const ticker = network.ticker;
  const balance = useBalance();
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const [recipients, setRecipients] = useState<Recipient[]>(() => [newRecipient()]);
  const [feeOnTop, setFeeOnTop] = useState(true);
  const [maxId, setMaxId] = useState<number | null>(null);
  const [target, setTarget] = useState(1);
  const [busy, setBusy] = useState(false);
  const walletPassword = useWalletPassword('send-password');
  const [sendError, setSendError] = useState<string | null>(null);
  const [sent, setSent] = useState<string | null>(null);
  const explorer = useExplorer();
  const notifyTx = useNotifyTx();
  const [saveAddress, setSaveAddress] = useState<string | null>(null);
  const book = useAddressBook();
  const bookEntries = sendEntries(book.data ?? []);
  const phone = usePhone();
  const bookButton = (r: { id: number; address: string }) => (
    <AddressBookButton
      entries={bookEntries}
      address={r.address}
      onPick={(entry) => update(r.id, { address: entry.address })}
      onSave={() => setSaveAddress(r.address)}
    />
  );
  const fee = useFeeRate(target);
  const router = useRouter();
  const params = useSearchParams();
  const utxos = useUtxos();
  const [coins, setCoins] = useState(() => params.get('coins') ?? '');
  const [payFromOpen, setPayFromOpen] = useState(false);
  const strategy = useCoinSelectionStrategy();
  const frozen = useFrozenCoins();
  const holds = useMemo(() => coinHolds(frozen.data?.frozen ?? [], frozen.data?.drafts ?? []), [frozen.data]);
  const freeCoins = useMemo(
    () =>
      [...(utxos.data ?? [])]
        .filter((u) => !isHeld(holds, utxoKey(u)))
        .sort(
          (a, b) =>
            Number((b.receivedAt?.seconds ?? 0n) - (a.receivedAt?.seconds ?? 0n)) || utxoKey(a).localeCompare(utxoKey(b)),
        ),
    [utxos.data, holds],
  );
  const picked = useMemo(() => pickCoins(coins, utxos.data ?? []), [coins, utxos.data]);
  const requiredInputs = picked.inputs;
  const coinsPending = coins !== '' && utxos.isPending;
  let coinsError: string | null = null;
  if (coins !== '' && utxos.error) {
    coinsError = `Could not read the UTXOs: ${errorText(utxos.error)}`;
  } else if (coins !== '' && !coinsPending && !picked.complete) {
    coinsError = 'A selected UTXO is not in the wallet.';
  }

  const parsed = recipients.map((r) => ({ ...r, sats: parseCoin(r.amount), address: r.address.trim() }));
  const filled = parsed.filter((r) => r.address || r.amount);
  const addressCounts = new Map<string, number>();
  for (const r of filled) {
    addressCounts.set(r.address, (addressCounts.get(r.address) ?? 0) + 1);
  }
  const rowError = (r: (typeof parsed)[number]) => {
    if (!r.address && !r.amount) {
      return null;
    }
    if (!r.address) {
      return 'Type an address.';
    }
    if ((addressCounts.get(r.address) ?? 0) > 1) {
      return 'Each address can appear one time.';
    }
    if (r.sats === null || r.sats <= 0n) {
      return 'Type an amount above 0.';
    }
    return null;
  };
  const valid = filled.length > 0 && filled.every((r) => rowError(r) === null);
  const amountSats = filled.reduce((sum, r) => sum + (r.sats ?? 0n), 0n);
  const maxAddress = parsed.find((r) => r.id === maxId)?.address ?? '';
  const destinations = Object.fromEntries(filled.map((r) => [r.address, r.sats ?? 0n]));
  const subtractFeeFromAmount = !feeOnTop && !maxAddress;

  const preview = useQuery({
    queryKey: [
      ...keys.l1,
      'previewSend',
      filled.map((r) => [r.address, `${r.sats}`]),
      fee.rate,
      subtractFeeFromAmount,
      maxAddress,
      requiredInputs.map(utxoKey),
      strategy.data?.order,
      [...holds.frozen, ...holds.locked].sort(),
    ],
    queryFn: () =>
      wallet.previewSend({
        destinations,
        feeRateSatPerVbyte: fee.rate,
        subtractFeeFromAmount,
        subtractFeeFromAddress: maxAddress,
        requiredInputs,
        coinOrder: strategy.data?.order,
      }),
    enabled:
      valid && !fee.isPending && !coinsPending && coinsError === null && strategy.data !== undefined && frozen.isSuccess,
    retry: false,
  });

  const feeSats = preview.data?.feeSats ?? null;
  const approx = preview.data?.feeIsEstimate ? '≈ ' : '';
  const feeAdded = feeOnTop && !maxAddress;
  const spendable = balance.data?.balance ? BigInt(Math.round(balance.data.balance.confirmedSats)) : null;
  const { notificationSats, youSend, balanceAfter } = sendTotals({
    amountSats,
    feeSats,
    notificationFeeSats: preview.data?.notificationFeeSats ?? 0n,
    feeAdded,
    spendableSats: spendable,
  });

  const update = (id: number, change: Partial<Recipient>) =>
    setRecipients((rows) => rows.map((r) => (r.id === id ? { ...r, ...change } : r)));

  const setMax = async (id: number) => {
    const available = coins !== '' ? requiredInputs.reduce((sum, u) => sum + u.amountSats, 0n) : spendable;
    if (available === null || coinsPending || coinsError !== null) {
      return;
    }
    const row = parsed.find((r) => r.id === id);
    const others = parsed.filter((r) => r.id !== id);
    const othersSats = others.reduce((sum, r) => sum + (r.sats ?? 0n), 0n);
    setSendError(null);
    let keepBack = 0n;
    if (row?.address) {
      try {
        const probe = await wallet.previewSend({
          destinations: {
            ...Object.fromEntries(others.filter((r) => r.address && r.sats).map((r) => [r.address, r.sats ?? 0n])),
            [row.address]: bip47NotificationDustSats,
          },
          feeRateSatPerVbyte: fee.rate,
          requiredInputs,
        });
        keepBack = notificationKeepBack(probe);
      } catch (err) {
        setSendError(`Could not calculate the fee: ${errorText(err)}`);
        return;
      }
    }
    const max = available - othersSats - keepBack;
    if (keepBack > 0n && max < bip47NotificationDustSats) {
      setSendError('The wallet has no coins left for the payment after the BIP47 notification.');
      return;
    }
    update(id, { amount: max > 0n ? coinInputText(max) : '0' });
    setMaxId(id);
  };

  const remove = (id: number) => {
    setRecipients((rows) => (rows.length === 1 ? [newRecipient()] : rows.filter((r) => r.id !== id)));
    if (maxId === id) {
      setMaxId(null);
    }
  };

  const clear = () => {
    setRecipients([newRecipient()]);
    setMaxId(null);
    setSendError(null);
    if (coins) {
      setCoins('');
      router.replace('/send');
    }
  };

  const send = async () => {
    const passwordOptions = walletPassword.take();
    setBusy(true);
    setSendError(null);
    setSent(null);
    try {
      const res = await wallet.sendTransaction(
        {
          destinations,
          feeRateSatPerVbyte: fee.rate,
          subtractFeeFromAmount,
          subtractFeeFromAddress: maxAddress,
          requiredInputs: sendInputs(requiredInputs, preview.data?.inputs),
        },
        passwordOptions,
      );
      setSent(res.txid);
      notifyTx('Transaction sent', res.txid);
      clear();
      await queryClient.invalidateQueries({ queryKey: keys.l1 });
    } catch (err) {
      setSendError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <>
      <SendReceiveTabs />
      <div className="flex min-h-0 flex-col gap-3 md:flex-row md:items-start">
        <Card className="min-w-0 px-4 pt-[14px] pb-4 md:flex-1">
          <div className="flex items-center justify-between">
            <h2 className="text-[16px] font-semibold">Pay to</h2>
            <Button variant="ghost" className="h-8 px-3" onClick={() => setRecipients((rows) => [...rows, newRecipient()])}>
              Add recipient
            </Button>
          </div>
          <div className="mt-[14px] grid grid-cols-[minmax(0,1fr)_7.5rem_40px] sm:grid-cols-[minmax(0,1fr)_220px_40px] gap-x-2 text-[12px] font-semibold">
            <span>Address</span>
            <span>Amount ({ticker.symbol})</span>
          </div>
          <div className="mt-2 flex flex-col gap-3">
            {parsed.map((r, i) => {
              const error = rowError(r);
              return (
                <div key={r.id} className="flex flex-col gap-1.5">
                  <div className="grid grid-cols-[minmax(0,1fr)_7.5rem_40px] sm:grid-cols-[minmax(0,1fr)_220px_40px] gap-x-2">
                    <TextInput
                      aria-label={`Address ${i + 1}`}
                      value={recipients[i].address}
                      onChange={(e) => update(r.id, { address: e.target.value })}
                      trailing={phone ? undefined : bookButton(r)}
                    />
                    <TextInput
                      aria-label={`Amount ${i + 1}`}
                      inputMode="decimal"
                      value={recipients[i].amount}
                      onChange={(e) => {
                        update(r.id, { amount: e.target.value });
                        if (maxId === r.id) {
                          setMaxId(null);
                        }
                      }}
                      trailing={<MaxButton onClick={() => void setMax(r.id)} />}
                    />
                    <button
                      type="button"
                      aria-label={`Remove recipient ${i + 1}`}
                      className="flex h-10 w-10 items-center justify-center rounded-control bg-sunken text-ink hover:bg-sunken/80"
                      onClick={() => remove(r.id)}
                    >
                      <CloseIcon size={14} />
                    </button>
                  </div>
                  {phone && <div className="flex">{bookButton(r)}</div>}
                  <InlineError>{error}</InlineError>
                </div>
              );
            })}
          </div>
          <label className="mt-3 flex w-fit cursor-pointer items-center gap-3 text-[13px]">
            <input type="checkbox" className="peer sr-only" checked={feeOnTop} onChange={(e) => setFeeOnTop(e.target.checked)} />
            <span
              className={cx(
                'flex h-6 w-6 items-center justify-center rounded-control border peer-focus-visible:outline-2 peer-focus-visible:outline-accent/60',
                feeOnTop ? 'border-accent bg-accent text-surface' : 'border-line bg-surface',
              )}
            >
              {feeOnTop && <CheckIcon size={14} />}
            </span>
            Add fee on top of amount
          </label>
        </Card>
        <Card className="flex w-full shrink-0 flex-col gap-4 p-4 md:w-[380px]">
          <div className="flex items-center justify-between">
            <h2 className="text-[16px] font-semibold">Summary</h2>
            <DotsMenu label="Summary menu" items={[{ label: 'Clear the form', onSelect: clear }]} />
          </div>
          <AmountBlock
            label="You send"
            amount={formatCoin(youSend, ticker.symbol)}
            subunits={formatSubunits(youSend, ticker.subunit)}
          />
          <DetailGroup>
            <DetailLine label="Recipients" value={`${filled.length}`} />
            <DetailLine label="Amount" value={formatCoin(amountSats)} />
            <DetailLine
              label="Pay from"
              value={
                <button type="button" onClick={() => setPayFromOpen(true)} className="inline-flex items-center gap-1 text-right font-semibold">
                  {coins !== '' && requiredInputs.length === 0
                    ? '-'
                    : payFromLabel(requiredInputs, ticker.symbol, strategy.data?.name ?? (strategy.error ? '-' : '…'))}
                  <CaretDownIcon size={10} className="shrink-0 text-ink-2" />
                </button>
              }
            />
            <DetailLine
              label="Fee"
              value={
                <Menu
                  className="inline-block"
                  items={feeTargets.map((t) => ({ label: feeTargetLabel(t), checked: t === target, onSelect: () => setTarget(t) }))}
                  trigger={(toggle) => (
                    <button type="button" onClick={toggle} className="inline-flex items-center gap-1 font-semibold">
                      {fee.isPending
                        ? '…'
                        : `${fee.estimated ? 'Estimate' : 'Minimum'} · ${formatRate(fee.rate)} ${ticker.subunitSingular}/vB`}
                      <CaretDownIcon size={10} className="text-ink-2" />
                    </button>
                  )}
                />
              }
            />
            <DetailLine label="Fee amount" value={feeSats !== null ? approx + formatCoin(feeSats) : '-'} />
            {notificationSats > 0n && <DetailLine label="BIP47 notification" value={approx + formatCoin(notificationSats)} />}
            <DetailLine label="Balance after" value={balanceAfter !== null ? formatCoin(balanceAfter) : '-'} />
          </DetailGroup>
          {fee.error && <InlineError>{errorText(fee.error)}</InlineError>}
          {coinsError && <InlineError>{coinsError}</InlineError>}
          {strategy.error && <InlineError>{`Could not read the coin selection strategy: ${errorText(strategy.error)}`}</InlineError>}
          {frozen.error && <InlineError>{`Could not read the frozen coins: ${errorText(frozen.error)}`}</InlineError>}
          {preview.error && <InlineError>{errorText(preview.error)}</InlineError>}
          {walletPassword.field}
          <Button className="w-full" busy={busy} disabled={!valid || !preview.data || coinsError !== null} onClick={send}>
            Create Transaction
          </Button>
          <InlineError>{sendError}</InlineError>
          {sent && (
            <div className="flex flex-wrap items-center gap-x-2 text-[13px] text-ink-2">
              <span>
                Sent. TXID <span className="font-semibold text-ink">{shortId(sent, 8)}</span>
              </span>
              {explorer && (
                <a href={explorer.tx(sent)} target="_blank" rel="noopener noreferrer" className="text-accent underline">
                  View transaction
                </a>
              )}
            </div>
          )}
        </Card>
      </div>
      {payFromOpen && strategy.data && (
        <PayFromDialog
          coins={freeCoins}
          selected={requiredInputs}
          strategy={strategy.data.value}
          unit={ticker.symbol}
          onSelect={(picked) => setCoins(picked.join(','))}
          onClose={() => setPayFromOpen(false)}
        />
      )}
      {saveAddress !== null && <SaveToBookDialog address={saveAddress} onClose={() => setSaveAddress(null)} />}
    </>
  );
}
