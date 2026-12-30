'use client';

import { type ReactNode, useEffect, useMemo, useState } from 'react';
import { MessagesPage } from '@/components/bitnames-chat';
import { type HeroOpen, useChainHero } from '@/components/chain-hero';
import { EntryReceipt } from '@/components/chain-history';
import { errorText } from '@/components/l1-overview';
import { Field } from '@/components/modern/field';
import { Icon } from '@/components/modern/icon';
import { Columns, DonePanel, Panel } from '@/components/modern/page';
import {
  Action,
  Amount,
  Button,
  Card,
  CardError,
  Empty,
  FactRow,
  FormError,
  GroupTitle,
  IconCircle,
  Note,
  PageHead,
  RoundButton,
  Row,
  SectionHead,
  SkeletonRows,
  StatCard,
  Link as TextLink,
  ValueRow,
} from '@/components/modern/parts';
import { Receipt, type ReceiptStep, receiptTime } from '@/components/modern/receipt';
import { MovePanel } from '@/components/sidechain-move';
import { TransactionNoteDialog } from '@/components/transaction-note';
import { TxidRow } from '@/components/txid-row';
import { copyText, cx } from '@/components/ui';
import { type BitName, BitNameEventKind } from '@/gen/web/v1/bitnames_pb';
import { useAppRouter } from '@/lib/app-router';
import { type BitNamesView, bitnamesPath, type ClaimState, daysText, findResult, hostWithPort } from '@/lib/bitnames';
import { bitnamesSlot, type NicknameDeposit, nicknameDeposit, payTargetOf, pegWaits } from '@/lib/bitnames-pay';
import {
  bitnamesFeeSats,
  DEFAULT_POSTAGE_SATS,
  nameHashHex,
  recordOf,
  useAllBitNames,
  useBitName,
  useBitNamesBalance,
  useBitNamesBlocks,
  useBitNamesStats,
  useClaimKeeper,
  useClaimName,
  useUpdateName,
  useYourNames,
  type YourName,
} from '@/lib/bitnames-queries';
import type { ChainEntry } from '@/lib/chain-home';
import { maturingDeposits, maturingText } from '@/lib/deposit-maturity';
import { chainHexColor } from '@/lib/drivechain-events';
import { groupThousands, shortId } from '@/lib/format';
import { useTransactionNotes } from '@/lib/labels';
import { useL1BlockSeconds } from '@/lib/overview-queries';
import { usePhone } from '@/lib/phone';
import { useL1Transactions, useNetwork } from '@/lib/queries';
import { usePublicSession } from '@/lib/rpc';
import { useMoney } from '@/lib/unit';
import { bitnamesAddressText } from '@/lib/wallet/browser-bitnames';
import { fromHex, toHex } from '@/lib/wallet/bytes';
import { depositMaturity } from '@/lib/wallet/thunder-maturity';
import type { NameDataChange } from '@/lib/wallet/types';
import { useDepositOutputs } from '@/lib/wallet-hooks';

const chainColor = chainHexColor('bitnames');

const sats = (n: bigint | number) => `${groupThousands(n)} sats`;

/** The name of a row: the plaintext of a claim or of the chain, else the short name hash. */
function nameText(nameHash: string, claimName: string | null, bitname: BitName | undefined): string {
  return claimName ?? (bitname?.plaintextName || shortId(nameHash));
}

const ownerText = (owner: Uint8Array) => bitnamesAddressText(owner);

function useDebounced<T>(value: T, ms = 300): T {
  const [shown, setShown] = useState(value);
  useEffect(() => {
    const timer = setTimeout(() => setShown(value), ms);
    return () => clearTimeout(timer);
  }, [value, ms]);
  return shown;
}

type Open =
  | HeroOpen
  | { kind: 'deposit'; entry: ChainEntry }
  | { kind: 'pegIn' }
  | { kind: 'find'; name: string }
  | { kind: 'claim'; nameHash: string }
  | { kind: 'why'; nameHash: string };

/** The pages of the BitNames chain. */
export function BitNamesPage({ view }: { view: BitNamesView }) {
  switch (view.kind) {
    case 'home':
      return <BitNamesHome initial={view.find ? { kind: 'find', name: '' } : null} />;
    case 'claim':
      return <BitNamesHome key={view.nameHash} initial={{ kind: 'claim', nameHash: view.nameHash }} />;
    case 'blocks':
      return <BlocksPage />;
    case 'name':
      return <NamePage key={view.nameHash} nameHash={view.nameHash} />;
    case 'messages':
      return <MessagesPage peer={view.peer} />;
  }
}

function BitNamesHome({ initial }: { initial: Open | null }) {
  const router = useAppRouter();
  const phone = usePhone();
  const yours = useYourNames();
  const keeperError = useClaimKeeper(yours.data);
  const stats = useBitNamesStats();
  const all = useAllBitNames();
  const [open, setOpen] = useState<Open | null>(initial);
  const [noteTxid, setNoteTxid] = useState<string | null>(null);
  const names = yours.data?.names ?? [];
  const close = () => setOpen(null);
  const openName = (nameHash: string) => router.push(bitnamesPath({ kind: 'name', nameHash }));
  const blocks = () => router.push(bitnamesPath({ kind: 'blocks' }));
  const openMessages = (peer: string | null) => router.push(bitnamesPath({ kind: 'messages', peer }));
  const balance = useBitNamesBalance();
  const { panel: heroPanel, hero, arriving } = useChainHero('bitnames', open, setOpen, close, balance, (entry) =>
    setOpen({ kind: 'deposit', entry }),
  );
  const l1Txs = useL1Transactions();
  const ownAddresses = useMemo(() => new Set([...(yours.data?.owners ?? [])].map((h) => bitnamesAddressText(fromHex(h)))), [yours.data]);
  const pegs = (l1Txs.data ?? []).some((tx) => pegWaits(tx, ownAddresses));
  const funds = balance.data
    ? {
        confirmed: balance.data.confirmedSats,
        waiting: pegs || balance.data.pendingSats + balance.data.maturingSats + arriving > 0n,
      }
    : undefined;

  let panel: ReactNode = heroPanel;
  if (open?.kind === 'deposit') {
    panel = <EntryReceipt entry={open.entry} chain="bitnames" onClose={close} />;
  } else if (open?.kind === 'pegIn') {
    panel = <MovePanel slot={bitnamesSlot} withdraw={false} onClose={close} />;
  } else if (open?.kind === 'find') {
    panel = (
      <FindPanel
        key="find"
        initial={open.name}
        names={names}
        owners={yours.data?.owners}
        funds={funds}
        onPeg={() => setOpen({ kind: 'pegIn' })}
        onClaimed={(nameHash) => setOpen({ kind: 'claim', nameHash })}
        onOpenName={openName}
        onMessage={openMessages}
        onClose={close}
      />
    );
  } else if (open?.kind === 'claim' || open?.kind === 'why') {
    const n = names.find((x) => x.nameHash === open.nameHash);
    if (open.kind === 'why') {
      panel = <WhyPanel onBack={() => setOpen({ kind: 'claim', nameHash: open.nameHash })} />;
    } else if (n) {
      panel = (
        <ClaimReceipt
          n={n}
          onClose={close}
          onWhy={() => setOpen({ kind: 'why', nameHash: n.nameHash })}
          onNote={setNoteTxid}
          onOpenName={() => openName(n.nameHash)}
          onTryAnother={() => setOpen({ kind: 'find', name: '' })}
          onBlocks={blocks}
        />
      );
    }
  }

  const rows = names.map((n) => (
    <NameRow
      key={n.nameHash}
      n={n}
      chevron={!phone}
      onClick={() =>
        n.state.kind === 'confirming' || n.state.kind === 'lost' ? setOpen({ kind: 'claim', nameHash: n.nameHash }) : openName(n.nameHash)
      }
    />
  ));

  return (
    <Columns panel={panel} phonePage={open?.kind === 'move' || open?.kind === 'pegIn'}>
      <div className="flex flex-col gap-4">
        <PageHead title="BitNames" actions={<RoundButton icon="search" label="Search" onClick={() => setOpen({ kind: 'find', name: '' })} />} />
        {hero([
          <Action key="find" icon="atSign" label="Get nickname" onClick={() => setOpen({ kind: 'find', name: '' })} />,
          <Action key="messages" icon="messageCircle" label="Messaging" onClick={() => openMessages(null)} />,
        ])}
        <CardError error={yours.error ? errorText(yours.error) : keeperError} />
        {names.length > 0 &&
          (phone ? (
            <>
              <SectionHead title="Your nicknames" />
              <Card className="py-3">{rows}</Card>
            </>
          ) : (
            <Card title="Your nicknames">{rows}</Card>
          ))}
        <SectionHead title="Explorer" actions={<TextLink label="See all ›" onClick={blocks} />} />
        <div className="grid grid-cols-2 gap-4">
          <StatCard
            title=""
            icon="clock"
            value={stats.data ? groupThousands(stats.data.pendingCount) : '-'}
            detail="pending BitNames"
            onClick={blocks}
          />
          <StatCard
            title=""
            icon="atSign"
            value={stats.data ? groupThousands(stats.data.registered24hCount) : '-'}
            detail="registered in last 24H"
            onClick={blocks}
          />
        </div>
        <Card title="All BitNames">
          <CardError error={all.error ? errorText(all.error) : null} />
          {all.isPending ? (
            <SkeletonRows label="Waiting for BitNames" />
          ) : (all.data?.bitnames.length ?? 0) === 0 ? (
            !all.error && <Empty>No nicknames yet.</Empty>
          ) : (
            all.data?.bitnames.map((b) => {
              const hash = toHex(b.nameHash);
              const own = names.find((n) => n.nameHash === hash);
              return (
                <Row
                  key={hash}
                  icon="atSign"
                  title={nameText(hash, own?.name ?? null, b)}
                  subtitle={shortId(ownerText(b.owner))}
                  onClick={() => openName(hash)}
                />
              );
            })
          )}
        </Card>
      </div>
      {noteTxid !== null && <NoteDialog txid={noteTxid} onClose={() => setNoteTxid(null)} />}
    </Columns>
  );
}

function NoteDialog({ txid, onClose }: { txid: string; onClose: () => void }) {
  const notes = useTransactionNotes();
  if (notes.walletId === undefined) {
    return null;
  }
  return <TransactionNoteDialog txid={txid} note={notes.data?.get(txid) ?? ''} walletId={notes.walletId} onClose={onClose} />;
}

function postageOf(bitname: BitName | undefined): bigint | undefined {
  return bitname?.data?.paymailFeeSats;
}

/** One row of Your nicknames. */
function NameRow({ n, chevron, onClick }: { n: YourName; chevron: boolean; onClick: () => void }) {
  const title = nameText(n.nameHash, n.name, n.bitname);
  const s = n.state;
  if (s.kind === 'confirming') {
    return <Row icon="hourglass" accent title={title} subtitle="Confirming" trailing={<Amount value={`${s.confirmations}/2`} />} chevron={chevron} onClick={onClick} />;
  }
  if (s.kind === 'lost') {
    return <Row leading={<IconCircle icon="x" negative />} title={title} subtitle="Claim lost" trailing={null} chevron={chevron} onClick={onClick} />;
  }
  if (s.kind === 'notFinal') {
    return <Row icon="atSign" title={title} subtitle={`Final in ~${daysText(s.daysLeft)}`} trailing={null} chevron={chevron} onClick={onClick} />;
  }
  const postage = postageOf(n.bitname);
  return (
    <Row
      icon="atSign"
      title={title}
      subtitle={shortId(n.nameHash)}
      trailing={postage === undefined ? null : <Amount value={sats(postage)} detail="postage" />}
      chevron={chevron}
      onClick={onClick}
    />
  );
}

/** "Get a nickname": a name field and what the chain says about the name. */
function FindPanel({
  initial,
  names,
  owners,
  funds,
  onPeg,
  onClaimed,
  onOpenName,
  onMessage,
  onClose,
}: {
  initial: string;
  names: YourName[];
  owners: ReadonlySet<string> | undefined;
  /** Undefined while the balance loads. Waiting is true while a peg to BitNames is not spendable yet. */
  funds: { confirmed: bigint; waiting: boolean } | undefined;
  onPeg: () => void;
  onClaimed: (nameHash: string) => void;
  onOpenName: (nameHash: string) => void;
  onMessage: (name: string) => void;
  onClose: () => void;
}) {
  const [text, setText] = useState(initial);
  const name = useDebounced(text.trim());
  const hash = name === '' ? '' : nameHashHex(name);
  const record = useBitName(hash);
  const claim = useClaimName();
  const { ticker } = useMoney();
  const [postageText, setPostageText] = useState(String(DEFAULT_POSTAGE_SATS));
  const [postageStep, setPostageStep] = useState(false);
  const postageSats = postageText.trim() === '' ? undefined : parseSats(postageText);
  const loaded = hash !== '' && record.data !== undefined ? { name, hash, bitname: record.data.bitname } : null;
  const [last, setLast] = useState(loaded);
  if (loaded && (loaded.hash !== last?.hash || loaded.bitname !== last.bitname)) {
    setLast(loaded);
  } else if (name === '' && last !== null) {
    setLast(null);
  }
  const shown = text.trim() === '' ? null : (loaded ?? last);
  const shownName = shown?.name ?? '';
  const shownHash = shown?.hash ?? '';
  const stale = shownName !== text.trim();
  const own = names.find((n) => n.nameHash === shownHash);
  const bitname = shown?.bitname;
  const result = shown && owners ? findResult(recordOf(bitname), own?.claim ? own.state : undefined, owners) : null;
  const postage = postageOf(bitname);
  const key = bitname?.data?.encryptionXpubkey;
  let body: ReactNode = null;
  let footer: ReactNode;
  switch (result?.kind) {
    case 'available': {
      const cost = 2n * bitnamesFeeSats;
      const short = funds !== undefined && funds.confirmed < cost;
      body = (
        <>
          <FactRow icon="circleCheck" positive title={`${shownName} is available`} />
          {short &&
            (funds.waiting ? (
              <FactRow icon="hourglass" accent title="Waiting for your peg" subtitle={`Your ${ticker.symbol} is ready to spend after ${depositMaturity} ${ticker.name} blocks.`} />
            ) : (
              <FactRow
                icon="wallet"
                title="BitNames wallet is empty"
                subtitle={`A nickname costs ${sats(cost)}. Peg ${ticker.symbol} from ${ticker.name} to BitNames first.`}
              />
            ))}
          <ValueRow
            label="Postage fee"
            value={postageSats === undefined || postageSats === null ? '' : sats(postageSats)}
            chevron
            onClick={() => setPostageStep(true)}
          />
        </>
      );
      footer = !short ? (
        <Button
          label="Get nickname"
          loading={claim.isPending}
          onClick={() => {
            if (!stale) {
              claim.mutate({ name: shownName, postageSats: postageSats ?? undefined }, { onSuccess: () => onClaimed(shownHash) });
            }
          }}
        />
      ) : funds.waiting ? (
        <Button label="Get nickname" onClick={null} />
      ) : (
        <Button label={`Peg ${ticker.symbol}`} onClick={onPeg} />
      );
      break;
    }
    case 'taken':
      body = (
        <>
          <FactRow icon="atSign" title={`${shownName} is taken`} subtitle="You can send BTC and messages to this nickname." />
          {postage !== undefined && <ValueRow label="Postage fee" value={sats(postage)} />}
          {key && <ValueRow label="Encryption key" value={shortId(toHex(key))} />}
        </>
      );
      footer = <Button label="Send message" onClick={() => onMessage(shownName)} />;
      break;
    case 'yours':
      body = <Row leading={<IconCircle icon="atSign" marked />} title={`${shownName} is yours`} trailing={null} onClick={null} dim={false} />;
      footer = <Button label="Open nickname" secondary onClick={() => onOpenName(shownHash)} />;
      break;
    case 'confirming':
      body = (
        <FactRow icon="hourglass" accent title={`${shownName} is confirming`} subtitle={`${result.confirmations} of 2 confirmations`} />
      );
      break;
  }
  if (postageStep) {
    return (
      <DonePanel title="Postage fee" onDone={postageSats === null ? null : () => setPostageStep(false)}>
        <div className="flex flex-col gap-4">
          <p className="text-[16px] leading-[1.35]">Postage is the amount other people must pay you for sending you a message.</p>
          <Field label="Postage in sats" value={postageText} onChange={setPostageText} inputMode="numeric" autoFocus />
        </div>
      </DonePanel>
    );
  }
  return (
    <Panel title="Get a nickname" onClose={onClose} footer={footer} busy={claim.isPending}>
      <div className="flex flex-col gap-2">
        <Field
          label="Name"
          value={text}
          onChange={setText}
          autoFocus
          trailing={<Icon name="search" size={18} className="shrink-0 text-ink-2" />}
        />
        <CardError error={record.error ? errorText(record.error) : null} />
        {body}
        <FormError error={claim.error ? errorText(claim.error) : null} />
      </div>
    </Panel>
  );
}

function claimTitle(name: string, s: ClaimState): string {
  switch (s.kind) {
    case 'confirming':
      return `Registering ${name}`;
    case 'lost':
      return `${name} is taken`;
    default:
      return `${name} is yours`;
  }
}

const finalDate = (registeredAt: Date) =>
  new Date(registeredAt.getTime() + 3 * 24 * 3600_000).toLocaleDateString('en-GB', { day: 'numeric', month: 'long' });

function claimSteps(n: YourName, s: ClaimState): ReceiptStep[] {
  const sent: ReceiptStep = {
    title: 'Reservation tx sent',
    detail: n.claim ? receiptTime(new Date(n.claim.reservedAt * 1000)) : '',
    state: 'done',
  };
  switch (s.kind) {
    case 'confirming':
      return [sent, { title: 'Registering', detail: `${s.confirmations} of 2 confirmations`, state: 'current' }];
    case 'lost':
      return [sent, { title: 'Claim lost', detail: 'An older claim got this nickname.', state: 'failed' }];
    case 'notFinal':
      return [
        sent,
        { title: 'Confirmed', detail: `Block ${groupThousands(s.block)}`, state: 'done' },
        { title: 'Final', detail: `In ~${daysText(s.daysLeft)}`, state: 'current' },
      ];
    case 'final': {
      const at = n.bitname?.registeredAt;
      return [
        sent,
        { title: 'Confirmed', detail: `Block ${groupThousands(s.block)}`, state: 'done' },
        { title: 'Final', detail: at ? `On ${finalDate(new Date(Number(at.seconds) * 1000))}` : '', state: 'done' },
      ];
    }
  }
}

/** The receipt of a claim of the wallet. */
function ClaimReceipt({
  n,
  onClose,
  onWhy,
  onNote,
  onOpenName,
  onTryAnother,
  onBlocks,
}: {
  n: YourName;
  onClose: () => void;
  onWhy: () => void;
  onNote: (txid: string) => void;
  onOpenName: () => void;
  onTryAnother: () => void;
  onBlocks: () => void;
}) {
  const s = n.state;
  const name = nameText(n.nameHash, n.name, n.bitname);
  const fee = (n.claim?.feeSats ?? 0n) * 2n;
  const txid = n.claim?.reservationTxid ?? '';
  const lost = s.kind === 'lost';
  return (
    <Receipt
      onClose={onClose}
      icon="atSign"
      accent={chainColor === undefined}
      color={chainColor}
      title={claimTitle(name, s)}
      rows={
        <>
          <ValueRow
            label={lost ? 'Network fee lost' : 'Network fee'}
            value={lost ? `-${sats(fee)}` : sats(fee)}
            valueClassName={lost ? 'text-negative' : undefined}
          />
          {txid && <TxidRow txid={txid} layer="sidechain" />}
        </>
      }
      steps={claimSteps(n, s)}
      buttons={
        s.kind === 'confirming' ? (
          <Button label="View in explorer" onClick={onBlocks} />
        ) : lost ? (
          <Button label="Try another" onClick={onTryAnother} />
        ) : (
          <Button label="Open nickname" onClick={onOpenName} />
        )
      }
    >
      <GroupTitle>Other Actions</GroupTitle>
      {(s.kind === 'confirming' || s.kind === 'notFinal') && <Row icon="clock" title="Why is this taking time?" onClick={onWhy} />}
      {txid && <Row icon="iconPen" title="Add Note" onClick={() => onNote(txid)} />}
    </Receipt>
  );
}

/** Why a claim takes days. */
function WhyPanel({ onBack }: { onBack: () => void }) {
  return (
    <Panel title="Why is this taking time?" onClose={onBack} onBack={onBack}>
      <div className="flex flex-col gap-4 text-[16px] leading-[1.35]">
        <p>
          Registering a nickname takes two steps. First the name is reserved privately as a hash, then revealed and registered one
          block later.
        </p>
        <p>This keeps anyone from seeing the name early and taking it first, so the oldest claim wins.</p>
        <p>For about 3 days after registration, an older claim can still take the name, and it cannot be sent to someone else.</p>
        <p>Your wallet handles both steps automatically, so you do not need to do anything.</p>
      </div>
    </Panel>
  );
}

/** "Claim your nickname": what a nickname gives, and the button that opens the find panel. */
/** The BitNames coins that a claim spends. */
const claimSats = 2n * bitnamesFeeSats;

/** The deposit step of a nickname claim, from the BitNames balance, the maturing deposits and the L1 pegs. */
export function useNicknameDeposit(): NicknameDeposit {
  const balance = useBitNamesBalance();
  const yours = useYourNames();
  const outputs = useDepositOutputs('bitnames');
  const l1Txs = useL1Transactions();
  const own = useMemo(() => new Set([...(yours.data?.owners ?? [])].map((h) => bitnamesAddressText(fromHex(h)))), [yours.data]);
  return nicknameDeposit(
    balance.data?.confirmedSats ?? 0n,
    claimSats,
    outputs ? maturingDeposits(outputs.outputs, outputs.l1Tip) : [],
    (l1Txs.data ?? []).filter((tx) => pegWaits(tx, own)),
  );
}

export function NicknameGuide({ onClose, onFind, onDeposit }: { onClose: () => void; onFind: () => void; onDeposit: () => void }) {
  const { coin } = useMoney();
  const blockSeconds = useL1BlockSeconds();
  const deposit = useNicknameDeposit();
  const ready = deposit.kind === 'ready';
  const depositText =
    deposit.kind === 'none'
      ? 'A small amount from L1 covers the fee'
      : deposit.kind === 'waiting'
        ? maturingText(coin(deposit.sats), deposit.blocks, blockSeconds)
        : `${coin(deposit.sats)} ready on BitNames`;
  return (
    <Receipt
      onClose={onClose}
      icon="atSign"
      accent={chainColor === undefined}
      color={chainColor}
      title="Claim your nickname"
      rows={
        <>
          <FactRow
            icon="atSign"
            title="A name, not an address"
            subtitle="People can send bitcoin to your nickname instead of a long address."
          />
          <FactRow icon="messageCircle" title="Private messages" subtitle="People can send private messages to your nickname." />
          <FactRow
            icon="badgeCheck"
            title="Yours on the chain forever"
            subtitle="Final on BitNames after about 3 days unless an older claim wins."
          />
          <GroupTitle>How it works</GroupTitle>
          <StepRow step={1} done={ready} title="Deposit coins to BitNames" subtitle={depositText} />
          <StepRow step={2} dim={!ready} title="Find and claim a nickname" subtitle="Search available names and pick yours" />
        </>
      }
      buttons={
        deposit.kind === 'none' ? (
          <Button label="Deposit to BitNames" onClick={onDeposit} />
        ) : (
          <Button label="Find a nickname" onClick={onFind} />
        )
      }
    />
  );
}

/** A numbered step in the style of a FactRow. A done step shows a check in place of its number. */
function StepRow({ step, title, subtitle, done = false, dim = false }: { step: number; title: string; subtitle: string; done?: boolean; dim?: boolean }) {
  return (
    <div className={cx('flex items-center gap-3 py-2.5', dim && 'opacity-50')}>
      {done ? (
        <IconCircle icon="check" />
      ) : (
        <span className="flex size-11 shrink-0 items-center justify-center rounded-full bg-canvas text-[16px] text-ink">{step}</span>
      )}
      <div className="flex min-w-0 flex-1 flex-col">
        <div className="truncate text-[16px] leading-[1.25]">{title}</div>
        <div className="line-clamp-2 min-h-[2.5em] text-[14px] leading-[1.25] text-ink-2">{subtitle}</div>
      </div>
    </div>
  );
}

const parseSats = (text: string): bigint | null => {
  const digits = text.replace(/\s/g, '');
  return /^\d{1,16}$/.test(digits) ? BigInt(digits) : null;
};


/** The mempool and the last blocks of BitNames. */
function BlocksPage() {
  const router = useAppRouter();
  const blocks = useBitNamesBlocks();
  return (
    <Columns>
      <div className="flex flex-col gap-4">
        <PageHead title="Explorer" onBack={() => router.push(bitnamesPath({ kind: 'home', find: false }))} />
        <Card title="Blocks">
          <CardError error={blocks.error ? errorText(blocks.error) : null} />
          {blocks.isPending ? (
            <SkeletonRows label="Waiting for BitNames" />
          ) : (
            blocks.data && (
              <>
                <Row
                  icon="clock"
                  title="Mempool"
                  subtitle={`${groupThousands(blocks.data.mempoolPendingCount)} pending BitNames`}
                  trailing={<Amount value={sats(blocks.data.mempoolFeeSats)} />}
                  onClick={null}
                  dim={false}
                />
                {blocks.data.blocks.map((b) => (
                  <Row
                    key={b.height}
                    icon="layers"
                    title={groupThousands(b.height)}
                    subtitle={`${groupThousands(b.registeredCount)} registered`}
                    trailing={<Amount value={sats(b.feeSats)} />}
                    onClick={null}
                    dim={false}
                  />
                ))}
              </>
            )
          )}
        </Card>
      </div>
    </Columns>
  );
}

/** The page of one name: its owner, its state, its history, and Advanced for a name of the wallet. */
function NamePage({ nameHash }: { nameHash: string }) {
  const router = useAppRouter();
  const record = useBitName(nameHash);
  const yours = useYourNames();
  const [advanced, setAdvanced] = useState(false);
  const [paying, setPaying] = useState(false);
  const l1Name = useNetwork().ticker.name;
  const own = yours.data?.names.find((n) => n.nameHash === nameHash);
  const bitname = record.data?.bitname;
  const mine = bitname !== undefined && yours.data?.owners.has(toHex(bitname.owner)) === true;
  const title = nameText(nameHash, own?.name ?? null, bitname);
  const s = own?.state;
  const pay = bitname?.plaintextName && !mine ? payTargetOf(bitname.plaintextName, bitname) : null;
  let panel: ReactNode = null;
  if (advanced && bitname && mine) {
    panel = <AdvancedPanel bitname={bitname} onClose={() => setAdvanced(false)} />;
  } else if (paying && pay) {
    panel = <MovePanel slot={null} withdraw={false} nickname={pay} onClose={() => setPaying(false)} />;
  }
  return (
    <Columns panel={panel}>
      <div className="flex flex-col gap-4">
        <PageHead title={title} onBack={() => router.push(bitnamesPath({ kind: 'home', find: false }))} />
        {pay && (
          <div className="flex gap-2">
            <Button label="Send message" onClick={() => router.push(bitnamesPath({ kind: 'messages', peer: pay.name }))} />
            <Button label={`Pay with ${l1Name}`} secondary onCanvas onClick={() => setPaying(true)} />
          </div>
        )}
        <CardError error={record.error ? errorText(record.error) : null} />
        {record.isPending ? (
          <Card>
            <SkeletonRows label="Waiting for BitNames" />
          </Card>
        ) : bitname === undefined ? (
          !record.error && (
            <Card>
              <Empty>Nickname not found.</Empty>
            </Card>
          )
        ) : (
          <>
            <Card>
              <ValueRow label="Owner" value={shortId(ownerText(bitname.owner))} onClick={() => void copyText(ownerText(bitname.owner))} />
              {s?.kind === 'notFinal' && (
                <FactRow
                  icon="clock"
                  title={`Final in ~${daysText(s.daysLeft)}`}
                  subtitle="An older claim can still take it, and you cannot send it yet."
                />
              )}
              {mine && s?.kind !== 'notFinal' && (
                <Row icon="layers" title="Advanced" subtitle="Optional keys, addresses, and postage fee" onClick={() => setAdvanced(true)} />
              )}
            </Card>
            {bitname.history.length > 0 && (
              <Card title="History">
                {bitname.history.flatMap((e) => {
                  const txid = toHex(e.txid);
                  const copy = () => void copyText(txid);
                  switch (e.kind) {
                    case BitNameEventKind.REGISTERED:
                      return [<Row key={txid} icon="badgeCheck" title="Confirmed" subtitle={`Block ${groupThousands(e.height)}`} onClick={copy} />];
                    case BitNameEventKind.UPDATED:
                      return [
                        <Row key={txid} icon="iconPen" title={`Updated at block ${groupThousands(e.height)}`} subtitle={shortId(txid)} onClick={copy} />,
                      ];
                    case BitNameEventKind.TRANSFERRED:
                      return [
                        <Row
                          key={txid}
                          icon="arrowRightLeft"
                          title={`Transferred at block ${groupThousands(e.height)}`}
                          subtitle={shortId(txid)}
                          onClick={copy}
                        />,
                      ];
                    default:
                      return [];
                  }
                })}
              </Card>
            )}
          </>
        )}
      </div>
    </Columns>
  );
}

/** A field change: unchanged, cleared, or a new value. */
function fieldChange(before: string, after: string): 'retain' | 'delete' | { set: string } {
  const a = after.trim();
  return a === before ? 'retain' : a === '' ? 'delete' : { set: a };
}

/** Advanced: the record data of a name of the wallet. */
function AdvancedPanel({ bitname, onClose }: { bitname: BitName; onClose: () => void }) {
  const data = bitname.data;
  const update = useUpdateName();
  const session = usePublicSession();
  const [reading, setReading] = useState(false);
  const [readError, setReadError] = useState<string | null>(null);
  const [domain, setDomain] = useState('');
  const [v4, setV4] = useState(data?.socketAddrV4 ?? '');
  const [v6, setV6] = useState(data?.socketAddrV6 ?? '');
  const postageBefore = data?.paymailFeeSats === undefined ? '' : String(data.paymailFeeSats);
  const [postage, setPostage] = useState(postageBefore);
  const keyBefore = data?.encryptionXpubkey !== undefined;
  const [key, setKey] = useState(keyBefore);
  const v4Change = fieldChange(data?.socketAddrV4 ?? '', v4);
  const v6Change = fieldChange(data?.socketAddrV6 ?? '', v6);
  const postageChange = fieldChange(postageBefore, postage);
  const postageSats = typeof postageChange === 'object' ? parseSats(postageChange.set) : null;
  const badPostage = typeof postageChange === 'object' && postageSats === null;
  const changed = domain.trim() !== '' || v4Change !== 'retain' || v6Change !== 'retain' || postageChange !== 'retain' || key !== keyBefore;
  const save = async () => {
    const change: NameDataChange = {
      socketAddrV4: v4Change,
      socketAddrV6: v6Change,
      paymailFeeSats: postageChange === 'retain' || postageChange === 'delete' ? postageChange : { set: postageSats ?? 0n },
      encryptionKey: key === keyBefore ? 'retain' : key ? 'own' : 'delete',
      commitment: 'retain',
    };
    if (domain.trim() !== '') {
      setReading(true);
      setReadError(null);
      try {
        const read = await session.bitnames.readBitNameCommitment({ address: hostWithPort(domain) });
        change.commitment = { set: read.commitment };
        change.socketAddrV4 = fieldChange(data?.socketAddrV4 ?? '', read.socketAddrV4);
        change.socketAddrV6 = fieldChange(data?.socketAddrV6 ?? '', read.socketAddrV6);
      } catch (err) {
        setReadError(errorText(err));
        return;
      } finally {
        setReading(false);
      }
    }
    update.mutate({ nameHash: toHex(bitname.nameHash), data: change }, { onSuccess: onClose });
  };
  return (
    <Panel
      title="Advanced"
      onClose={onClose}
      busy={update.isPending || reading}
      footer={<Button label="Save changes" loading={update.isPending || reading} onClick={changed && !badPostage ? () => void save() : null} />}
    >
      <div className="flex flex-col gap-3">
        <GroupTitle>Where your record lives</GroupTitle>
        <Field label="Domain" value={domain} onChange={setDomain} />
        <Field label="IPv4 address" value={v4} onChange={setV4} />
        <Field label="IPv6 address" value={v6} onChange={setV6} />
        {data?.commitment && <ValueRow label="Commitment" value={shortId(toHex(data.commitment))} />}
        <GroupTitle>Messages</GroupTitle>
        <Field label="Postage in sats" value={postage} onChange={setPostage} inputMode="numeric" />
        <Row
          icon="shield"
          title="Private messages"
          subtitle="Encryption key of this wallet"
          trailing={<Amount value={key ? 'On' : 'Off'} />}
          chevron
          onClick={() => setKey(!key)}
        />
        {changed && (
          <>
            <GroupTitle>Changes</GroupTitle>
            {typeof v4Change === 'object' && <ValueRow label="IPv4 address" value={v4Change.set} />}
            {typeof v6Change === 'object' && <ValueRow label="IPv6 address" value={v6Change.set} />}
            {postageSats !== null && <ValueRow label="Postage fee" value={sats(postageSats)} />}
            {key !== keyBefore && <ValueRow label="Private messages" value={key ? 'On' : 'Off'} />}
            <ValueRow label="Network fee" value={sats(bitnamesFeeSats)} />
            <Note>Updates are stored on-chain and require a network fee.</Note>
          </>
        )}
        <FormError error={readError ?? (update.error ? errorText(update.error) : null)} />
      </div>
    </Panel>
  );
}
