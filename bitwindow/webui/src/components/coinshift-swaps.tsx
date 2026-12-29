'use client';

import { useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { useCopy } from '@/components/modern/copy';
import { Labelled } from '@/components/modern/field';
import { Icon, type ModernIconName } from '@/components/modern/icon';
import { Panel, ToolPage } from '@/components/modern/page';
import {
  Amount,
  BigValue,
  Button,
  Card,
  CardError,
  Empty,
  FormError,
  Link,
  PillTabs,
  RoundButton,
  Row,
  SectionHead,
  SkeletonRows,
  SumRow,
} from '@/components/modern/parts';
import { useFeeRate } from '@/components/send';
import { cx } from '@/components/ui';
import type { Swap } from '@/gen/coinshift/v1/coinshift_pb';
import {
  blocksLeft,
  type BuyPhase,
  buyPhase,
  defaultConfirmations,
  longCoin,
  mainchainBlock,
  offers,
  ownOffers,
  reservationNote,
  reservations,
  type SellPhase,
  type SwapBook,
  type SwapTab,
  sellNotes,
  sellPhase,
  sellStates,
  shortHex,
  swapLifetime,
  swapPrice,
  swapTabs,
  swapTitle,
} from '@/lib/coinshift';
import {
  coinshiftKey,
  swapFeeSats,
  useAcceptSwap,
  useCancelSwap,
  useClaimSwap,
  useCoinshiftBalance,
  useCreateSwap,
  usePaySwap,
  usePaymentPreview,
  useSwapBook,
} from '@/lib/coinshift-queries';
import { groupThousands, parseCoin } from '@/lib/format';
import { usePhone } from '@/lib/phone';
import { useNetwork, useWallets } from '@/lib/queries';
import { defaultFeeTarget } from '@/lib/wallet';
import { useWalletBalance } from '@/lib/wallet-hooks';

type Open = { kind: 'offer'; id: string } | { kind: 'pay'; id: string } | { kind: 'create' } | null;

const ecx = (sats: bigint) => `${longCoin(sats)} ECX`;
const btc = (sats: bigint) => `${longCoin(sats)} BTC`;
const sats = (value: bigint) => `${groupThousands(value)} sats`;

/** Reads the swaps before the Swap page opens. */
export function PrefetchSwaps() {
  useSwapBook();
  return null;
}

/** The Buy ECX and Sell ECX page of Coinshift, with its panels. */
export function SwapsPage() {
  const queryClient = useQueryClient();
  const book = useSwapBook();
  const phone = usePhone();
  const [tab, setTab] = useState<SwapTab>('buy');
  const [open, setOpen] = useState<Open>(null);
  const close = () => setOpen(null);
  const data = book.data;
  const find = (id: string) => data?.swaps.find((s) => s.id === id);

  let panel: ReactNode = null;
  const target = open !== null && open.kind !== 'create' ? find(open.id) : undefined;
  if (data && open?.kind === 'create') {
    panel = <CreateOfferPanel book={data} onClose={close} />;
  } else if (data && target && open?.kind === 'pay') {
    panel = <PayPanel book={data} swap={target} onClose={close} />;
  } else if (data && target && open?.kind === 'offer') {
    panel = data.mine.has(target.creatorAddress) ? (
      <OwnOfferPanel book={data} swap={target} onClose={close} />
    ) : (
      <OfferPanel book={data} swap={target} onReserved={() => setOpen({ kind: 'pay', id: target.id })} onClose={close} />
    );
  }

  return (
    <ToolPage
      title="CoinShift"
      head={!phone}
      actions={
        <RoundButton icon="refreshCw" label="Refresh" onClick={() => void queryClient.invalidateQueries({ queryKey: coinshiftKey() })} />
      }
      tabs={<PillTabs tabs={swapTabs} selected={tab} onChange={setTab} onCard={false} />}
      panel={panel}
    >
      <CardError error={book.error ? errorText(book.error) : null} />
      {!data ? (
        book.isPending && (
          <Card>
            <SkeletonRows label="Waiting for swaps to load" />
          </Card>
        )
      ) : tab === 'buy' ? (
        <BuyTab book={data} onOpen={setOpen} />
      ) : (
        <SellTab book={data} onOpen={setOpen} />
      )}
    </ToolPage>
  );
}

/** A list of rows: a heading over the card on a phone, a title in the card on a wider screen. */
function Section({ title, trailing, children }: { title: string; trailing?: ReactNode; children: ReactNode }) {
  const phone = usePhone();
  if (phone) {
    return (
      <div className="flex flex-col gap-4">
        <SectionHead title={title} size={24} actions={trailing} />
        <Card className="py-3">{children}</Card>
      </div>
    );
  }
  return (
    <Card title={title} trailing={trailing}>
      {children}
    </Card>
  );
}

function Grey({ children }: { children: ReactNode }) {
  return <span className="text-[14px] leading-[1.25] text-ink-2">{children}</span>;
}

function BuyTab({ book, onOpen }: { book: SwapBook; onOpen: (open: Open) => void }) {
  const phone = usePhone();
  const mine = reservations(book);
  const list = offers(book);
  return (
    <>
      {mine.length > 0 && (
        <Section title="My Reservations">
          {mine.map((swap) => (
            <ReservationRow key={swap.id} book={book} swap={swap} onOpen={() => onOpen({ kind: 'pay', id: swap.id })} />
          ))}
        </Section>
      )}
      <Section title="Offers" trailing={phone && <Grey>{`BTC tip ${groupThousands(book.mainchainHeight)}`}</Grey>}>
        {list.length === 0 ? (
          <Empty>No open offers</Empty>
        ) : (
          list.map((swap) => {
            const own = book.mine.has(swap.creatorAddress);
            return phone ? (
              <Row
                key={swap.id}
                icon="arrowRightLeft"
                title={swapTitle(swap)}
                subtitle={`${own ? 'Mine · ' : ''}${swapPrice(swap)} BTC/ECX`}
                chevron
                onClick={() => onOpen({ kind: 'offer', id: swap.id })}
              />
            ) : (
              <Row
                key={swap.id}
                icon="arrowRightLeft"
                title={swapTitle(swap)}
                subtitle={`Open until block ${groupThousands(mainchainBlock(book, swap.expiresAtHeight))}`}
                trailing={<Amount value={swapPrice(swap)} detail="BTC per ECX" />}
                chevron
                onClick={() => onOpen({ kind: 'offer', id: swap.id })}
              />
            );
          })
        )}
      </Section>
    </>
  );
}

function ReservationRow({ book, swap, onOpen }: { book: SwapBook; swap: Swap; onOpen: () => void }) {
  const phase = buyPhase(book, swap);
  const fee = useFeeRate(defaultFeeTarget);
  usePaymentPreview(phase.kind === 'pay' ? swap : null, fee.rate);
  const left = phase.kind === 'pay' || phase.kind === 'tooLate' ? phase.blocksLeft : phase.kind === 'lapsed' ? 0 : null;
  return (
    <Row
      icon="arrowRightLeft"
      accent
      title={swapTitle(swap)}
      subtitle={reservationNote(phase)}
      trailing={left === null ? undefined : <Amount value={String(left)} detail="blocks left" />}
      chevron
      onClick={onOpen}
    />
  );
}

function SellTab({ book, onOpen }: { book: SwapBook; onOpen: (open: Open) => void }) {
  const balance = useCoinshiftBalance();
  const own = ownOffers(book);
  const locked = own.filter((s) => sellPhase(book, s) !== 'completed' && sellPhase(book, s) !== 'closed');
  const received = own.filter((s) => sellPhase(book, s) === 'completed');
  const sum = (list: Swap[], pick: (s: Swap) => bigint) => list.reduce((total, s) => total + pick(s), 0n);
  return (
    <>
      <Section title="Your offers" trailing={<Link label="Create offer" onClick={() => onOpen({ kind: 'create' })} />}>
        {own.length === 0 ? (
          <Empty>You have no offers</Empty>
        ) : (
          own.map((swap) => {
            const phase = sellPhase(book, swap);
            return (
              <Row
                key={swap.id}
                icon="arrowRightLeft"
                accent={phase === 'reserved' || phase === 'paid'}
                title={swapTitle(swap)}
                subtitle={phase === 'open' ? `Open until block ${groupThousands(mainchainBlock(book, swap.expiresAtHeight))}` : sellNotes[phase]}
                onClick={() => onOpen({ kind: 'offer', id: swap.id })}
              />
            );
          })
        )}
      </Section>
      <Section title="Balance">
        <CardError error={balance.error ? errorText(balance.error) : null} />
        <SumRow label="Available" value={balance.data ? ecx(balance.data.availableSats) : '—'} />
        <SumRow label="Locked in swaps" value={ecx(sum(locked, (s) => s.l2AmountSats))} />
        <SumRow label="BTC received" value={btc(sum(received, (s) => s.l1AmountSats))} />
        <SumRow label="BTC tip" value={groupThousands(book.mainchainHeight)} />
      </Section>
    </>
  );
}

function lifetime(book: SwapBook, swap: Swap, prefix: string): string {
  return `${prefix} ${groupThousands(mainchainBlock(book, swap.expiresAtHeight))} (${groupThousands(blocksLeft(book, swap.expiresAtHeight))} left)`;
}

/** C2: an offer of another wallet, which the wallet can reserve. */
function OfferPanel({ book, swap, onReserved, onClose }: { book: SwapBook; swap: Swap; onReserved: () => void; onClose: () => void }) {
  const balance = useCoinshiftBalance();
  const accept = useAcceptSwap();
  const available = balance.data?.availableSats;
  const empty = available !== undefined && available < swapFeeSats;
  return (
    <Panel
      title="Offer"
      onClose={onClose}
      busy={accept.isPending}
      footer={
        <>
          <FormError error={accept.error ? errorText(accept.error) : null} />
          <Button
            label="Reserve"
            loading={accept.isPending}
            onClick={empty || available === undefined ? null : () => accept.mutate({ swap, sentAt: book.sidechainHeight }, { onSuccess: onReserved })}
          />
          {empty && <PanelNote>You need ECX to pay the reservation fee.</PanelNote>}
        </>
      }
    >
      <BigValue value={ecx(swap.l2AmountSats)} detail={`For ${btc(swap.l1AmountSats)}`} />
      <SumRow label="Price" value={`${swapPrice(swap)} BTC`} />
      <SumRow label="Fee" value={ecx(swapFeeSats)} />
      <SumRow label="Available" value={available === undefined ? '—' : ecx(available)} />
      <SumRow label="Confirmations until final" value={String(swap.requiredConfirmations)} />
      <SumRow label="Lifetime" value={lifetime(book, swap, 'BTC block')} />
      <SumRow label="Offer" value={shortHex(swap.id)} />
    </Panel>
  );
}

/** The grey text under the button of a panel. */
function PanelNote({ children }: { children: ReactNode }) {
  return <p className="pt-3 text-[14px] leading-[1.25] text-ink-2">{children}</p>;
}

type StepState = 'done' | 'now' | 'wait' | 'next';

const stepIcons: ModernIconName[] = ['check', 'arrowUp', 'badgeCheck'];

function stepsOf(phase: BuyPhase): [StepState, StepState, StepState] {
  switch (phase.kind) {
    case 'pay':
    case 'tooLate':
      return ['done', 'now', 'next'];
    case 'lapsed':
      return ['done', 'next', 'next'];
    case 'confirming':
      return ['done', 'done', 'wait'];
    case 'ready':
      return ['done', 'done', 'now'];
    case 'final':
      return ['done', 'done', 'done'];
  }
}

/** Reserve, pay, prove: three marks with links. */
function Steps({ states }: { states: [StepState, StepState, StepState] }) {
  return (
    <div className="flex items-center justify-center py-1" role="list" aria-label="Steps">
      {states.map((state, i) => (
        <div key={stepIcons[i]} className="flex items-center" role="listitem">
          {i > 0 && <span className={cx('h-0.5 w-14', states[i - 1] === 'done' ? 'bg-ink' : 'bg-line')} />}
          <span
            className={cx(
              'flex size-10 items-center justify-center rounded-full',
              state === 'done' && 'bg-ink text-surface',
              state === 'now' && 'bg-accent text-white',
              state === 'wait' && 'border-2 border-accent text-accent',
              state === 'next' && 'border-2 border-line text-ink-2',
            )}
          >
            <Icon name={state === 'done' ? 'check' : state === 'wait' ? 'clock' : stepIcons[i]} size={18} />
          </span>
        </div>
      ))}
    </div>
  );
}

/** One bar for each confirmation that the payment needs. */
function ConfirmationBars({ confirmations, required }: { confirmations: number; required: number }) {
  return (
    <div className="flex gap-1.5 pt-4 pb-2" role="img" aria-label={`${confirmations} of ${required}`}>
      {Array.from({ length: required }, (_, i) => (
        // biome-ignore lint/suspicious/noArrayIndexKey: the bars of one payment keep their order.
        <span key={i} className={cx('h-2 flex-1 rounded-full', i < confirmations ? 'bg-ink' : 'bg-line')} />
      ))}
    </div>
  );
}

function PayAddress({ address }: { address: string }) {
  const { copy, copied } = useCopy();
  return (
    <div className="pt-3 pb-2">
      <Labelled label="Pay exactly this address">
        <button
          type="button"
          onClick={() => copy(address)}
          aria-label={copied === address ? 'Copied' : 'Copy address'}
          className="flex items-center gap-3 rounded-[14px] bg-canvas py-3.5 pr-4 pl-4 text-left hover:brightness-95"
        >
          <span className="min-w-0 flex-1 text-[16px] leading-[1.25] break-all">{address}</span>
          <Icon name={copied === address ? 'check' : 'copy'} size={20} className="shrink-0 text-ink-2" />
        </button>
      </Labelled>
    </div>
  );
}

/** C3 to C3d: the Pay sheet of a reservation of the wallet, from the payment to the claim. */
function PayPanel({ book, swap, onClose }: { book: SwapBook; swap: Swap; onClose: () => void }) {
  const phase = buyPhase(book, swap);
  const fee = useFeeRate(defaultFeeTarget);
  const preview = usePaymentPreview(phase.kind === 'pay' ? swap : null, fee.rate);
  const pay = usePaySwap();
  const claim = useClaimSwap();
  const wallets = useWallets();
  const l1 = useWalletBalance('l1');
  const name = wallets.data?.wallets.find((w) => w.id === wallets.data?.activeWalletId)?.name ?? '';
  const busy = pay.isPending || claim.isPending;
  const error = pay.error ?? claim.error ?? preview.error;

  let body: ReactNode;
  let footer: ReactNode = null;
  switch (phase.kind) {
    case 'pay':
    case 'tooLate':
      body = (
        <>
          <PayAddress address={swap.l1RecipientAddress} />
          <SumRow label="Amount" value={sats(swap.l1AmountSats)} />
          <SumRow label="Pay from" value={`${name} · ${l1.data ? btc(l1.data.confirmedSats) : '—'}`} />
          <SumRow label="Fee" value={preview.data ? sats(preview.data.feeSats) : '—'} />
          <SumRow label="Pay deadline" value={`BTC block ${groupThousands(phase.deadline)}`} />
          <SumRow label="Blocks left" value={String(phase.blocksLeft)} />
        </>
      );
      footer = (
        <>
          <FormError error={error ? errorText(error) : null} />
          <Button
            label="Pay Now"
            loading={pay.isPending}
            onClick={phase.kind === 'pay' && preview.data && !book.reserving.has(swap.id) ? () => pay.mutate({ swap, feeRate: fee.rate }) : null}
          />
          <PanelNote>
            {phase.kind === 'pay'
              ? 'The payment includes a small data output linking it to this reservation and your ECX address.'
              : 'Not enough blocks are left to confirm the payment, so Pay is disabled.'}
          </PanelNote>
        </>
      );
      break;
    case 'lapsed':
      body = (
        <>
          <SumRow label="Pay deadline" value={`BTC block ${groupThousands(phase.deadline)}`} />
          <SumRow label="Blocks left" value="0" />
          <PanelNote>This reservation lapsed before payment, so Pay is disabled.</PanelNote>
        </>
      );
      footer = <Button label="Pay Now" onClick={null} />;
      break;
    case 'confirming':
    case 'ready':
      body = (
        <>
          <ConfirmationBars confirmations={phase.confirmations} required={phase.required} />
          <SumRow label="Confirmations until final" value={`${phase.confirmations} of ${phase.required}`} />
          {phase.kind === 'confirming' && (
            <>
              <SumRow label="Reservation" value={shortHex(swap.id)} />
              <PanelNote>BTC payment sent and awaiting confirmations; the wallet prompts for the Prove step when ready.</PanelNote>
            </>
          )}
        </>
      );
      footer = (
        <>
          <FormError error={error ? errorText(error) : null} />
          <Button label="Prove" loading={claim.isPending} onClick={phase.kind === 'ready' ? () => claim.mutate(swap) : null} />
        </>
      );
      break;
    case 'final':
      body = (
        <p className="pt-4 text-center text-[16px] leading-[1.25] font-medium">
          Final: the payout is yours; a BTC reorg can no longer change it
        </p>
      );
      break;
  }

  return (
    <Panel title="Pay" onClose={onClose} busy={busy} footer={footer}>
      <BigValue value={btc(swap.l1AmountSats)} detail={`For ${ecx(swap.l2AmountSats)} · Reserved`} />
      <div className="pb-2">
        <Steps states={stepsOf(phase)} />
      </div>
      {body}
    </Panel>
  );
}

/** C5 and D3: an offer of the wallet. */
function OwnOfferPanel({ book, swap, onClose }: { book: SwapBook; swap: Swap; onClose: () => void }) {
  const cancel = useCancelSwap();
  const phase: SellPhase = sellPhase(book, swap);
  return (
    <Panel
      title="Offer"
      onClose={onClose}
      busy={cancel.isPending}
      footer={
        phase === 'open' && (
          <>
            <FormError error={cancel.error ? errorText(cancel.error) : null} />
            <Button label="Cancel offer" secondary loading={cancel.isPending} onClick={() => cancel.mutate({ swap, sentAt: book.sidechainHeight }, { onSuccess: onClose })} />
            <PanelNote>Canceling this offer returns the ECX to Available.</PanelNote>
          </>
        )
      }
    >
      <BigValue value={ecx(swap.l2AmountSats)} detail={`For ${btc(swap.l1AmountSats)}`} />
      <SumRow label="State" value={sellStates[phase]} />
      <SumRow label="Price" value={`${swapPrice(swap)} BTC`} />
      <SumRow label="Confirmations until final" value={String(swap.requiredConfirmations)} />
      <SumRow label="Lifetime" value={lifetime(book, swap, 'Block')} />
      <SumRow label="Offer" value={shortHex(swap.id)} />
    </Panel>
  );
}

/** C4, C4a and D2: a new offer, then its review. */
function CreateOfferPanel({ book, onClose }: { book: SwapBook; onClose: () => void }) {
  const phone = usePhone();
  const network = useNetwork();
  const create = useCreateSwap();
  const [sell, setSell] = useState('');
  const [get, setGet] = useState('');
  const [review, setReview] = useState(false);
  const sellSats = parseCoin(sell);
  const getSats = parseCoin(get);
  const confirmations = defaultConfirmations(network.id);
  const until = `Block ${groupThousands(book.mainchainHeight + swapLifetime(network.id))}`;
  const ready = sellSats !== null && sellSats > 0n && getSats !== null && getSats > 0n;
  const rows = (
    <>
      <SumRow label="Confirmations until final" value={String(confirmations)} />
      <SumRow label="Lifetime" value={until} />
    </>
  );

  if (review && sellSats !== null && getSats !== null) {
    return (
      <Panel
        title="Create offer"
        onClose={onClose}
        busy={create.isPending}
        footer={
          <>
            <FormError error={create.error ? errorText(create.error) : null} />
            <Button
              label="Confirm"
              loading={create.isPending}
              onClick={() =>
                create.mutate({ l2AmountSats: sellSats, l1AmountSats: getSats, requiredConfirmations: confirmations }, { onSuccess: onClose })
              }
            />
          </>
        }
      >
        <BigValue value={ecx(sellSats)} detail="You sell" />
        <SumRow label="You get" value={btc(getSats)} />
        {rows}
        <SumRow label="BTC tip" value={groupThousands(book.mainchainHeight)} />
      </Panel>
    );
  }

  return (
    <Panel title="Create offer" onClose={onClose} footer={<Button label="Create offer" onClick={ready ? () => setReview(true) : null} />}>
      {phone ? (
        <div className="pt-2 pb-4">
          <Labelled label="You sell">
            <label className="flex items-center gap-2 rounded-[14px] bg-canvas px-4 py-3.5 text-[24px] leading-[1.25] font-medium">
              <input
                aria-label="You sell"
                inputMode="decimal"
                autoComplete="off"
                placeholder={longCoin(0n)}
                value={sell}
                onChange={(e) => setSell(e.target.value.replace(',', '.'))}
                className="min-w-0 flex-1 bg-transparent outline-none placeholder:text-ink-2"
              />
              <span>ECX</span>
            </label>
          </Labelled>
        </div>
      ) : (
        <div className="flex flex-col items-center pt-3 pb-5">
          <label className="flex max-w-full items-baseline justify-center gap-2.5 text-[34px] leading-[1.25] font-medium">
            <input
              aria-label="You sell"
              inputMode="decimal"
              autoComplete="off"
              placeholder="0"
              value={sell}
              style={{ width: `${Math.max(1, sell.length)}ch` }}
              onChange={(e) => setSell(e.target.value.replace(',', '.'))}
              className="max-w-full bg-transparent p-0 text-center outline-none placeholder:text-ink-2"
            />
            <span className="shrink-0">ECX</span>
          </label>
          <span className="pt-1.5 text-[16px] leading-[1.25] text-ink-2">You sell</span>
        </div>
      )}
      <div className="pb-2">
        <Labelled label="You get (BTC)">
          <input
            aria-label="You get (BTC)"
            inputMode="decimal"
            autoComplete="off"
            placeholder={longCoin(0n)}
            value={get}
            onChange={(e) => setGet(e.target.value.replace(',', '.'))}
            className="min-h-[52px] rounded-[14px] bg-canvas px-4 text-[16px] outline-none placeholder:text-ink-2"
          />
        </Labelled>
      </div>
      {rows}
    </Panel>
  );
}

