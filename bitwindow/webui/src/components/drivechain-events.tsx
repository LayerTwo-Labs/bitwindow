'use client';

import { useRouter } from 'next/navigation';
import { useSyncExternalStore } from 'react';
import { ListCard } from '@/components/modern/page';
import { Amount, Button, IconCircle, Link, Row, SectionHead, ValueRow } from '@/components/modern/parts';
import { Receipt, receiptTime } from '@/components/modern/receipt';
import { useActivity } from '@/components/sidechain-activity';
import { TxidRow } from '@/components/txid-row';
import { copyText } from '@/components/ui';
import { type DrivechainEvent, DrivechainEventKind } from '@/gen/drivechain/v1/drivechain_pb';
import { type ActivityItem, eventTime } from '@/lib/activity';
import { chainIconName, chainTint } from '@/lib/chain-icons';
import {
  chainHexColor,
  drivechainEventChain,
  drivechainEventDate,
  drivechainEventId,
  drivechainEventName,
  drivechainEventTitle,
  drivechainReceiptSteps,
  drivechainReceiptTitle,
  drivechainRowValue,
  eventsBesides,
  isOwnDrivechainEvent,
  type OwnDrivechain,
  ownDrivechain,
  waitingDeposits,
} from '@/lib/drivechain-events';
import { blockPath } from '@/lib/explorer';
import { confirmationsText, groupThousands, shortId } from '@/lib/format';
import { publicMode } from '@/lib/mode';
import { useDrivechainActivity } from '@/lib/overview-queries';
import { usePublicSession } from '@/lib/rpc';
import { txidOrder } from '@/lib/sidechain-admin';
import { chainOfSlot } from '@/lib/sidechains';
import type { Ticker } from '@/lib/ticker';
import { useMoney, useMoneyOf } from '@/lib/unit';

function usePublicOwnDrivechain(items: readonly ActivityItem[]): OwnDrivechain {
  const session = usePublicSession();
  const state = useSyncExternalStore(session.subscribe, session.snapshot, session.snapshot);
  return ownDrivechain(items, state.status === 'open' ? state.wallet.thunderAddresses() : []);
}

/** What marks a drivechain event as one of the browser wallet. Null in node mode. */
export const useOwnDrivechain: (items: readonly ActivityItem[]) => OwnDrivechain | null = publicMode
  ? usePublicOwnDrivechain
  : () => null;

/** One event of the drivechain. showChain false leaves out the chain name, on a page of one chain. */
export function DrivechainEventRow({
  event,
  now,
  showChain = true,
  isMine = false,
  onClick,
}: {
  event: DrivechainEvent;
  now: Date;
  showChain?: boolean;
  /** True for a deposit or withdrawal of the wallet. */
  isMine?: boolean;
  onClick: () => void;
}) {
  const money = useMoney();
  const [value, detail] = drivechainRowValue(event, money);
  const time = drivechainEventDate(event);
  const chain = drivechainEventChain(event);
  return (
    <Row
      leading={<IconCircle icon={chainIconName(chain)} marked={isMine} className={chainTint(chain)} />}
      title={drivechainEventTitle(event.kind)}
      subtitle={[showChain ? drivechainEventName(event) : '', time ? eventTime(time, now) : ''].filter((s) => s).join(' · ')}
      trailing={<Amount value={value} detail={detail} />}
      onClick={onClick}
    />
  );
}

/** A deposit of the wallet that waits in the mempool, in the parts of a deposit event row. */
export function MempoolDepositRow({ item, showChain, onClick }: { item: ActivityItem; showChain: boolean; onClick: () => void }) {
  const money = useMoney();
  const chain = item.slot === null ? '' : chainOfSlot(item.slot);
  return (
    <Row
      leading={<IconCircle icon={chainIconName(chain)} className={chainTint(chain)} />}
      title={drivechainEventTitle(DrivechainEventKind.DEPOSIT)}
      subtitle={[showChain ? (item.toAccountName ?? '') : '', 'Pending'].filter((s) => s).join(' · ')}
      trailing={<Amount value={money.bare(item.amountSats)} detail={confirmationsText(item.confirmations)} />}
      onClick={onClick}
    />
  );
}

/**
 * The deposits of the wallet in the mempool, then the newest drivechain events of the chain in slot, with "See All" over them.
 * onlyMine keeps only the events of the browser wallet.
 */
export function DrivechainActivitySection({
  slot,
  onlyMine = false,
  onOpen,
  onMove,
  onSeeAll,
}: {
  slot: number | null;
  onlyMine?: boolean;
  onOpen: (event: DrivechainEvent) => void;
  onMove: (item: ActivityItem) => void;
  /** Null leaves out "See All". */
  onSeeAll: (() => void) | null;
}) {
  const activity = useDrivechainActivity();
  const moves = useActivity();
  const now = new Date();
  const waiting = waitingDeposits(moves.items, slot).slice(0, 3);
  const own = useOwnDrivechain(moves.items);
  const events = eventsBesides(activity.events, waiting)
    .filter((e) => (slot === null || e.slot === slot) && (!onlyMine || own === null || isOwnDrivechainEvent(e, own)))
    .slice(0, 3 - waiting.length);
  return (
    <div className="flex flex-col gap-3">
      <SectionHead title="Drivechain Activity" actions={onSeeAll && <Link label="See All ›" onClick={onSeeAll} />} />
      <ListCard
        error={activity.error}
        loading={activity.loading && waiting.length === 0 ? 'Loading drivechain events' : null}
        empty="No drivechain events in the last blocks"
      >
        {[
          ...waiting.map((m) => <MempoolDepositRow key={m.id} item={m} showChain={slot === null} onClick={() => onMove(m)} />),
          ...events.map((e) => (
            <DrivechainEventRow
              key={drivechainEventId(e)}
              event={e}
              now={now}
              showChain={slot === null}
              isMine={own !== null && isOwnDrivechainEvent(e, own)}
              onClick={() => onOpen(e)}
            />
          )),
        ]}
      </ListCard>
    </div>
  );
}

/** The receipt of one drivechain event, with every field the chain gives. */
export function DrivechainEventReceipt({
  event: e,
  ticker,
  onClose,
}: {
  event: DrivechainEvent;
  ticker: Ticker;
  onClose: () => void;
}) {
  const money = useMoneyOf(ticker);
  const router = useRouter();
  const now = new Date();
  const time = drivechainEventDate(e);
  const chain = drivechainEventChain(e);
  const color = chainHexColor(chain);
  const amount =
    (e.kind === DrivechainEventKind.DEPOSIT || e.kind === DrivechainEventKind.WITHDRAWAL_PAID) && e.amountSatoshi > 0n
      ? e.amountSatoshi
      : null;
  const copy = (label: string, value: string) => (
    <ValueRow key={label} label={label} value={shortId(value)} title={value} onClick={() => void copyText(value)} />
  );
  return (
    <Receipt
      onClose={onClose}
      icon={chainIconName(chain)}
      accent={color === undefined}
      color={color}
      title={drivechainReceiptTitle(e, money)}
      address={e.address}
      rows={
        <>
          {amount !== null && <ValueRow label="Amount" value={money.other(amount)} />}
          <ValueRow label="Sidechain" value={`${drivechainEventName(e)} · Slot ${e.slot}`} />
          {time && <ValueRow label="Date" value={receiptTime(time, now)} />}
          {e.kind === DrivechainEventKind.WITHDRAWAL_PAID && <ValueRow label="Payouts" value={`${e.payoutCount}`} />}
          {e.kind === DrivechainEventKind.WITHDRAWAL_VOTE && (
            <ValueRow label="Blocks Left" value={groupThousands(e.blocksLeft)} />
          )}
          {e.bmmFeeSats !== undefined && <ValueRow label="Fee" value={money.coin(e.bmmFeeSats)} />}
          {e.m6id !== '' && copy('Bundle', txidOrder(e.m6id))}
          {e.bmmCommitment !== '' && copy('h*', e.bmmCommitment)}
          {e.txid !== '' && <TxidRow txid={e.txid} />}
          <ValueRow label="Block" value={groupThousands(e.blockHeight)} />
        </>
      }
      steps={drivechainReceiptSteps(e, ticker.name, now)}
      buttons={
        e.blockHash !== '' && <Button label="View in Explorer" onClick={() => router.push(blockPath(e.blockHash))} />
      }
    />
  );
}
