import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useEffect, useMemo, useRef, useState } from 'react';
import { bookLabel, SaveToBookPanel } from '@/components/address-book';
import { Home } from '@/components/homepage';
import { errorText } from '@/components/l1-overview';
import { AmountField, FieldButton, FieldRow } from '@/components/modern/field';
import { DonePanel, Panel, useBack } from '@/components/modern/page';
import {
  Amount,
  Button,
  CardError,
  ChoiceRow,
  Done,
  Empty,
  FormError,
  GroupTitle,
  Row,
  SumRow,
  Link as TextLink,
} from '@/components/modern/parts';
import { CoinAmountField } from '@/components/modern/unit';
import { useNotifyTx } from '@/components/notifications';
import { PayFromPanel } from '@/components/pay-from';
import { MovePanel } from '@/components/sidechain-move';
import { TxidRow } from '@/components/txid-row';
import { cx } from '@/components/ui';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { canSaveToBook, receiveLabels, sendEntries, useAddressBook } from '@/lib/address-book';
import { hasBitcoinScheme, parseBitcoinUri } from '@/lib/bip21';
import { sendInputs, useCoinSelectionStrategy } from '@/lib/coin-selection';
import { coinInputText, parseCoin, shortAddress, shortId } from '@/lib/format';
import { coinLabel, useCoinLabels } from '@/lib/labels';
import { useRouter, useSearchParams } from '@/lib/navigation';
import { keys, useFeeRate, useFrozenCoins, useNetwork, useSlots, useUtxos } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import {
  bip47NotificationDustSats,
  feeChoiceLabel,
  feeRateLabel,
  notificationKeepBack,
  sendFeeTargetLabel,
  sendFeeTargets,
  sendTotals,
} from '@/lib/send';
import { depositSatsError, type SendDeposit as SendDepositAddress, sendDeposit } from '@/lib/sidechains';
import { useMoney } from '@/lib/unit';
import { coinHolds, isHeld, payFromLabel, pickCoins, utxoKey } from '@/lib/utxos';
import { useWalletBalance } from '@/lib/wallet-hooks';

type Recipient = { id: number; address: string; amount: string; requestError: string | null };

let nextId = 1;
const newRecipient = (): Recipient => ({ id: nextId++, address: '', amount: '', requestError: null });

/** The vbytes of one more P2WPKH input. */
const inputVBytes = 68;

/** The payments and the sidechain deposits of the rows of a send. */
function sendOutputs(rows: { address: string; sats: bigint | null; deposit: SendDepositAddress }[]) {
  const destinations: { [address: string]: bigint } = {};
  const deposits: { slot: number; destination: string; amountSats: bigint }[] = [];
  for (const r of rows) {
    if (r.deposit && 'slot' in r.deposit) {
      deposits.push({ slot: r.deposit.slot, destination: r.address, amountSats: r.sats ?? 0n });
    } else {
      destinations[r.address] = r.sats ?? 0n;
    }
  }
  return { destinations, deposits };
}

/** A deposit address in the form, with the amount to peg. */
type Peg = { slot: number; to: string; amount: string };

/** A payment that went out. */
type Sent = { txid: string; sats: bigint; address: string | null; recipients: number };

/** The panel on top of the Send form. */
type View =
  | { kind: 'form' }
  | { kind: 'recipient'; id: number }
  | { kind: 'book'; id: number; from: 'form' | 'recipient' }
  | { kind: 'save'; id: number; address: string }
  | { kind: 'fee' }
  | { kind: 'payFrom' };

/** The Send panel of L1. */
export function SendPanel({ onClose }: { onClose: () => void }) {
  const network = useNetwork();
  const ticker = network.ticker;
  const money = useMoney();
  const coin = money.coin;
  const balance = useWalletBalance('l1');
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const notifyTx = useNotifyTx();
  const router = useRouter();
  const params = useSearchParams();
  const book = useAddressBook();
  const bookEntries = sendEntries(book.data ?? []);
  const coinLabels = useCoinLabels();
  const utxos = useUtxos();
  const strategy = useCoinSelectionStrategy();
  const frozen = useFrozenCoins();
  const slots = useSlots();
  const [peg, setPeg] = useState<Peg | null>(null);
  const [recipients, setRecipients] = useState<Recipient[]>(() => [newRecipient()]);
  const [subtractFee, setSubtractFee] = useState(false);
  const [maxId, setMaxId] = useState<number | null>(null);
  const [target, setTarget] = useState<number | null>(1);
  const [customRate, setCustomRate] = useState('');
  const [busy, setBusy] = useState(false);
  const [sendError, setSendError] = useState<string | null>(null);
  const [queued, setQueued] = useState<string | null>(null);
  const [sent, setSent] = useState<Sent | null>(null);
  const [view, setView] = useState<View>({ kind: 'form' });
  const [focused, setFocused] = useState<number | null>(null);
  const [coins, setCoins] = useState(() => params.get('coins') ?? '');
  const fee = useFeeRate(target ?? 1);
  const typedRate = Number(customRate);
  const rate = target === null ? (customRate !== '' && typedRate > 0 ? typedRate : null) : fee.rate;
  const holds = useMemo(() => coinHolds(frozen.data?.frozen ?? [], frozen.data?.drafts ?? []), [frozen.data]);
  const labelOf = useMemo(() => {
    const own = coinLabels.data ?? new Map<string, string>();
    const receive = receiveLabels(book.data ?? []);
    return (u: (typeof freeCoins)[number]) => coinLabel(u, own, receive);
  }, [coinLabels.data, book.data]);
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

  const single = recipients.length === 1;
  const slotSet = useMemo(() => new Set(slots.data?.keys() ?? []), [slots.data]);
  const parsed = recipients.map((r) => ({
    ...r,
    sats: parseCoin(r.amount),
    address: r.address.trim(),
    deposit: sendDeposit(r.address.trim(), slotSet),
  }));
  const filled = parsed.filter((r) => r.address || r.amount);
  const addressCounts = new Map<string, number>();
  for (const r of filled) {
    addressCounts.set(r.address, (addressCounts.get(r.address) ?? 0) + 1);
  }
  const addressError = (r: (typeof parsed)[number]) => {
    if (r.requestError) {
      return r.requestError;
    }
    if (!r.address && r.amount) {
      return 'Type an address.';
    }
    if (r.address && (addressCounts.get(r.address) ?? 0) > 1) {
      return 'Each address can appear one time.';
    }
    return null;
  };
  const amountError = (r: (typeof parsed)[number]) => {
    if (!r.address || !r.amount) {
      return null;
    }
    if (r.sats === null || r.sats <= 0n) {
      return 'Type an amount above 0.';
    }
    return r.deposit && 'slot' in r.deposit ? depositSatsError(r.sats, ticker.symbol) : null;
  };
  const valid =
    filled.length > 0 &&
    filled.every(
      (r) =>
        r.address &&
        addressError(r) === null &&
        amountError(r) === null &&
        !(r.deposit && 'error' in r.deposit) &&
        r.sats !== null &&
        r.sats > 0n,
    ) &&
    rate !== null;
  const formError = (): string | null => {
    if (filled.length === 0 || filled.some((r) => !r.address)) {
      return 'Please enter an address for all recipients.';
    }
    const badAddress = filled.map(addressError).find((e) => e !== null);
    if (badAddress) {
      return badAddress;
    }
    if (filled.some((r) => r.amount.trim() === '')) {
      return 'Please enter an amount for all recipients.';
    }
    if (filled.some((r) => r.sats === null || r.sats <= 0n)) {
      return 'Please enter a valid amount for all recipients.';
    }
    if (rate === null) {
      return 'Please enter a valid fee.';
    }
    return null;
  };
  const amountSats = filled.reduce((sum, r) => sum + (r.sats ?? 0n), 0n);
  const maxAddress = parsed.find((r) => r.id === maxId)?.address ?? '';
  const { destinations, deposits } = sendOutputs(filled);
  const subtractFeeFromAmount = single && subtractFee && !maxAddress;

  const previewKey = [
    ...keys.l1,
    'previewSend',
    filled.map((r) => [r.address, `${r.sats}`]),
    rate,
    subtractFeeFromAmount,
    maxAddress,
    requiredInputs.map(utxoKey),
    strategy.data?.order,
    [...holds.frozen, ...holds.locked].sort(),
  ];
  const request = JSON.stringify([recipients, subtractFee, maxId, target, customRate, coins]);
  const preview = useQuery({
    queryKey: previewKey,
    queryFn: () =>
      wallet.previewSend({
        destinations,
        deposits,
        feeRateSatPerVbyte: rate ?? 1,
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
  const feeAdded = !subtractFeeFromAmount && !maxAddress;
  const spendable = balance.data?.confirmedSats ?? null;
  const { notificationSats, balanceAfter } = sendTotals({
    amountSats,
    feeSats,
    notificationFeeSats: preview.data?.notificationFeeSats ?? 0n,
    feeAdded,
    spendableSats: spendable,
  });

  const update = (id: number, change: Partial<Recipient>) =>
    setRecipients((rows) => rows.map((r) => (r.id === id ? { ...r, ...change } : r)));

  const setAddress = (id: number, address: string, pasted = false) => {
    update(id, { address, requestError: null });
    if (pasted) {
      openRequest(id, address);
    }
  };

  /** Opens Peg for a deposit address. Splits a payment request in the address field into the address and the amount. */
  const openRequest = (id: number, text: string) => {
    const to = text.trim();
    const deposit = slots.data ? sendDeposit(to, slotSet) : null;
    if (deposit !== null) {
      if ('error' in deposit) {
        update(id, { requestError: deposit.error });
      } else if (single) {
        setPeg({ slot: deposit.slot, to, amount: recipients.find((r) => r.id === id)?.amount ?? '' });
      }
      return;
    }
    if (!hasBitcoinScheme(text)) {
      return;
    }
    try {
      const request = parseBitcoinUri(text);
      update(id, {
        address: request.address,
        requestError: null,
        ...(request.amountSats !== null ? { amount: coinInputText(request.amountSats) } : {}),
      });
    } catch (err) {
      update(id, { requestError: err instanceof Error ? err.message : String(err) });
    }
  };

  const setMax = async (id: number) => {
    const available = coins !== '' ? requiredInputs.reduce((sum, u) => sum + u.amountSats, 0n) : spendable;
    if (available === null || coinsPending || coinsError !== null) {
      return;
    }
    const row = parsed.find((r) => r.id === id);
    const others = parsed.filter((r) => r.id !== id);
    const othersSats = others.reduce((sum, r) => sum + (r.sats ?? 0n), 0n);
    setSendError(null);
    if (row?.deposit && 'slot' in row.deposit) {
      try {
        const sats = await depositMax(row, others.filter((r) => r.address && r.sats), available - othersSats);
        update(id, { amount: sats > 0n ? coinInputText(sats) : '0' });
      } catch (err) {
        setSendError(`Could not calculate the fee: ${errorText(err)}`);
      }
      return;
    }
    let keepBack = 0n;
    if (row?.address) {
      try {
        const probe = await wallet.previewSend({
          ...sendOutputs([
            ...others.filter((r) => r.address && r.sats),
            { ...row, sats: bip47NotificationDustSats },
          ]),
          feeRateSatPerVbyte: rate ?? 1,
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

  /** The largest deposit that budgetSats pays with the fee on top. A deposit cannot pay the fee from its amount. */
  const depositMax = async (row: (typeof parsed)[number], others: (typeof parsed)[number][], budgetSats: bigint) => {
    const feeRate = rate ?? 1;
    let feeSats = 0n;
    let last: unknown;
    for (let i = 0; i < 8 && budgetSats > feeSats; i++) {
      const sats = budgetSats - feeSats;
      try {
        const probe = await wallet.previewSend({
          ...sendOutputs([...others, { ...row, sats }]),
          feeRateSatPerVbyte: feeRate,
          requiredInputs,
        });
        if (probe.feeSats <= feeSats) {
          return sats;
        }
        feeSats = probe.feeSats;
      } catch (err) {
        last = err;
        feeSats += BigInt(Math.ceil(feeRate * inputVBytes));
      }
    }
    if (last !== undefined) {
      throw last;
    }
    return 0n;
  };

  const addRecipient = () => {
    const added = newRecipient();
    setRecipients((rows) => [...rows, added]);
    setView({ kind: 'recipient', id: added.id });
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
    setSubtractFee(false);
    setSendError(null);
    setView({ kind: 'form' });
    if (coins) {
      setCoins('');
      router.replace('/send');
    }
  };

  const send = async () => {
    setBusy(true);
    setSendError(null);
    try {
      const res = await wallet.sendTransaction({
        destinations,
        deposits,
        feeRateSatPerVbyte: rate ?? 1,
        subtractFeeFromAmount,
        subtractFeeFromAddress: maxAddress,
        requiredInputs: sendInputs(requiredInputs, preview.data?.inputs),
      });
      setSent({
        txid: res.txid,
        sats: amountSats,
        address: filled.length === 1 ? filled[0].address : null,
        recipients: filled.length,
      });
      notifyTx('Transaction sent', res.txid);
      clear();
      await queryClient.invalidateQueries({ queryKey: keys.l1 });
    } catch (err) {
      setSendError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  const latestSend = useRef(send);
  latestSend.current = send;
  useEffect(() => {
    if (queued === null) {
      return;
    }
    if (queued !== request || preview.error || coinsError !== null) {
      setQueued(null);
    } else if (preview.data) {
      setQueued(null);
      void latestSend.current();
    }
  }, [queued, request, preview.data, preview.error, coinsError]);

  if (peg) {
    return <MovePanel slot={peg.slot} withdraw={false} to={peg.to} amount={peg.amount} onClose={onClose} />;
  }

  if (sent) {
    return <SentPanel sent={sent} amount={coin(sent.sats)} onClose={onClose} />;
  }

  const back = () => setView({ kind: 'form' });
  const nameOf = (address: string) => bookEntries.find((e) => e.address === address && e.label !== '')?.label;
  const amountField = (r: (typeof parsed)[number]) => (
    <CoinAmountField
      value={r.amount}
      onChange={(amount) => {
        update(r.id, { amount });
        if (maxId === r.id) {
          setMaxId(null);
        }
      }}
      ticker={ticker}
      onMax={() => void setMax(r.id)}
    />
  );
  const addressField = (r: (typeof parsed)[number], onBook: () => void) => (
    <div
      onFocus={() => setFocused(r.id)}
      onBlur={() => {
        setFocused(null);
        openRequest(r.id, r.address);
      }}
    >
      <FieldRow
        icon="arrowUp"
        label="To"
        placeholder="Address or payment request"
        value={recipients.find((x) => x.id === r.id)?.address ?? ''}
        onChange={(text) => setAddress(r.id, text, text.length - r.address.length > 1)}
        onSubmit={() => openRequest(r.id, r.address)}
        error={addressError(r)}
        trailing={
          r.address === '' ? (
            <span className="flex shrink-0 items-center gap-1">
              <PasteLink onPaste={(text) => setAddress(r.id, text, true)} />
              <FieldButton icon="bookOpen" label="Address Book" onClick={onBook} />
            </span>
          ) : undefined
        }
      />
    </div>
  );

  if (view.kind === 'book') {
    const done = () => (view.from === 'form' ? back() : setView({ kind: 'recipient', id: view.id }));
    return (
      <Panel title="Address Book" onBack={done} onClose={onClose}>
        {book.error ? (
          <CardError error={errorText(book.error)} />
        ) : (
          bookEntries.length === 0 && <Empty>No addresses saved</Empty>
        )}
        {bookEntries.map((entry) => (
          <Row
            key={`${entry.id}`}
            icon="atSign"
            title={entry.label === '' ? 'No label' : bookLabel(entry)}
            subtitle={shortAddress(entry.address, 10, 10)}
            onClick={() => {
              setAddress(view.id, entry.address);
              done();
            }}
          />
        ))}
      </Panel>
    );
  }

  if (view.kind === 'save') {
    return (
      <SaveToBookPanel
        address={view.address}
        onBack={() => setView({ kind: 'recipient', id: view.id })}
        onClose={onClose}
      />
    );
  }

  if (view.kind === 'recipient') {
    const r = parsed.find((x) => x.id === view.id);
    if (r) {
      return (
        <DonePanel title="Recipient" onDone={back} error={sendError}>
          {!single && amountField(r)}
          {addressField(r, () => setView({ kind: 'book', id: r.id, from: 'recipient' }))}
          <Row
            icon="bookOpen"
            title="Pick from Address Book"
            onClick={() => setView({ kind: 'book', id: r.id, from: 'recipient' })}
          />
          {book.isSuccess && canSaveToBook(book.data, r.address) && (
            <Row
              icon="atSign"
              title="Save to Address Book"
              onClick={() => setView({ kind: 'save', id: r.id, address: r.address })}
            />
          )}
          {!single && (
            <Row
              icon="x"
              title="Remove Recipient"
              onClick={() => {
                remove(r.id);
                back();
              }}
            />
          )}
        </DonePanel>
      );
    }
  }

  if (view.kind === 'fee') {
    return (
      <DonePanel title="Fee" onDone={back} error={fee.error ? errorText(fee.error) : null}>
        {sendFeeTargets.map((t) => (
          <ChoiceRow
            key={t}
            icon="clock"
            title={sendFeeTargetLabel(t)}
            subtitle={t === target && !fee.isPending ? feeRateLabel(fee.rate, ticker.subunitSingular) : undefined}
            selected={t === target}
            onClick={() => setTarget(t)}
          />
        ))}
        <ChoiceRow
          icon="iconPen"
          title={sendFeeTargetLabel(null)}
          selected={target === null}
          onClick={() => {
            setTarget(null);
            if (customRate === '') {
              setCustomRate(`${fee.rate}`);
            }
          }}
        />
        {target === null && (
          <AmountField value={customRate} onChange={setCustomRate} unit={`${ticker.subunitSingular}/vB`} />
        )}
        {single && (
          <>
            <GroupTitle>Who Pays the Fee</GroupTitle>
            <ChoiceRow
              icon="plus"
              title="You"
              subtitle="Add fee on top of amount"
              selected={!subtractFee}
              onClick={() => setSubtractFee(false)}
            />
            <ChoiceRow
              icon="minus"
              title="The Recipient"
              subtitle="Take the fee from the amount"
              selected={subtractFee}
              onClick={() => setSubtractFee(true)}
            />
          </>
        )}
      </DonePanel>
    );
  }

  if (view.kind === 'payFrom') {
    return (
      <PayFromPanel
        coins={freeCoins}
        coinsError={utxos.error ? `Could not read the UTXOs: ${errorText(utxos.error)}` : frozen.error ? errorText(frozen.error) : null}
        selected={requiredInputs}
        strategy={strategy.data?.value ?? 0}
        labelOf={labelOf}
        sendError={sendError}
        onSelect={(keys) => setCoins(keys.join(','))}
        onBack={back}
      />
    );
  }

  const shownError =
    coinsError ??
    (strategy.error ? `Could not read the coin selection strategy: ${errorText(strategy.error)}` : null) ??
    (frozen.error ? `Could not read the frozen coins: ${errorText(frozen.error)}` : null) ??
    (fee.error ? errorText(fee.error) : null) ??
    (balance.error ? errorText(balance.error) : null) ??
    parsed.map(amountError).find((e) => e !== null) ??
    (preview.error ? errorText(preview.error) : null) ??
    sendError;
  const knownFee = valid && !preview.error ? feeSats : null;

  return (
    <Panel
      title="Send"
      onClose={onClose}
      busy={busy}
      menu={[{ label: 'Clear All', onSelect: clear }]}
      footer={
        <>
          {notificationSats > 0n && <SumRow label="BIP47 Notification" value={approx + coin(notificationSats)} />}
          <SumRow
            label="Balance After"
            value={balanceAfter !== null && knownFee !== null ? coin(balanceAfter) : '—'}
          />
          <div className="h-3" />
          <FormError error={shownError} />
          <Button
            label="Send"
            loading={busy || queued !== null}
            onClick={() => {
              const error = formError();
              if (error !== null) {
                setSendError(error);
              } else if (coinsError === null) {
                setQueued(request);
              }
            }}
          />
        </>
      }
    >
      {single ? (
        amountField(parsed[0])
      ) : (
        <div className="flex justify-center pt-3 pb-5">
          <div className="max-w-full truncate text-[40px] leading-[1.25] font-medium">
            {coin(amountSats)}
          </div>
        </div>
      )}
      {parsed.map((r) => {
        const error = addressError(r);
        if (single && (r.address === '' || error !== null || focused === r.id)) {
          return <div key={r.id}>{addressField(r, () => setView({ kind: 'book', id: r.id, from: 'form' }))}</div>;
        }
        return (
          <Row
            key={r.id}
            icon="arrowUp"
            title={nameOf(r.address) ?? 'To'}
            titleClassName={cx(error !== null && 'text-negative')}
            subtitle={r.address === '' ? 'No address' : shortId(r.address, single ? 10 : 5)}
            trailing={single ? undefined : <Amount value={coin(r.sats ?? 0n)} />}
            chevron={!single}
            onClick={() => setView({ kind: 'recipient', id: r.id })}
          />
        );
      })}
      <Row
        icon="coins"
        title="Pay From"
        subtitle={
          coins !== '' && requiredInputs.length === 0
            ? '-'
            : requiredInputs.length === 0
              ? 'Any UTXO'
              : payFromLabel(requiredInputs, money, '')
        }
        onClick={() => setView({ kind: 'payFrom' })}
      />
      <Row
        icon="clock"
        title="Fee"
        subtitle={
          knownFee !== null
            ? approx + coin(knownFee)
            : feeChoiceLabel(target, fee.isPending ? null : rate, ticker.subunitSingular)
        }
        onClick={() => setView({ kind: 'fee' })}
      />
      <Row icon="plus" title="Add Recipient" onClick={addRecipient} />
    </Panel>
  );
}

/** The Paste link of the address field. A failed read shows its message. */
function PasteLink({ onPaste }: { onPaste: (text: string) => void }) {
  const [error, setError] = useState<string | null>(null);
  const paste = async () => {
    setError(null);
    try {
      const text = (await navigator.clipboard.readText()).trim();
      if (text) {
        onPaste(text);
      }
    } catch (err) {
      setError(`Could not paste: ${err instanceof Error ? err.message : String(err)}`);
    }
  };
  return (
    <span className="flex flex-col items-end">
      <TextLink label="Paste" onClick={() => void paste()} />
      {error && (
        <span role="alert" className="text-[13px] text-negative">
          {error}
        </span>
      )}
    </span>
  );
}

function SentPanel({ sent, amount, onClose }: { sent: Sent; amount: string; onClose: () => void }) {
  return (
    <DonePanel onDone={onClose}>
      <Done
        title={sent.address === null ? `Sent ${amount} to ${sent.recipients} recipients` : `Sent ${amount} to`}
        address={sent.address ?? undefined}
      >
        <TxidRow txid={sent.txid} />
      </Done>
    </DonePanel>
  );
}

/** The Send page: the Send panel in the right column. */
export function SendPage() {
  const back = useBack();
  return <Home panel={<SendPanel onClose={back} />} />;
}
