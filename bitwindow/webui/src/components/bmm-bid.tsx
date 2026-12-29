'use client';

import { ConnectError } from '@connectrpc/connect';
import { keepPreviousData, useQuery } from '@tanstack/react-query';
import { Panel } from '@/components/modern/page';
import { Amount, CardError, GroupTitle, IconCircle, Row, ValueRow } from '@/components/modern/parts';
import { TxidRow } from '@/components/txid-row';
import { cx } from '@/components/ui';
import { BidStatus } from '@/gen/web/v1/bmm_pb';
import { eventTime } from '@/lib/activity';
import {
  bidEntries,
  bidExplainer,
  bidFeeRate,
  bidHeroSubtitle,
  bidHeroTitle,
  bidRowStatus,
  bidRowTitle,
  bidsByTxid,
  bidsHeading,
  bmmCopy,
  type ShownBid,
  txidBytes,
  txidHex,
  winningBid,
} from '@/lib/bmm';
import { slotIconName, slotTint } from '@/lib/chain-icons';
import { shortId, timeAgo } from '@/lib/format';
import { publicMode } from '@/lib/mode';
import { useSidechains } from '@/lib/queries';
import { usePublicSession } from '@/lib/rpc';
import { useMoney } from '@/lib/unit';
import { toHex } from '@/lib/wallet/bytes';

export type Bids = { bids: ReadonlyMap<string, ShownBid>; error: string | null };

const noBids: Bids = { bids: new Map(), error: null };

function readError(err: unknown): string {
  return ConnectError.from(err).rawMessage;
}

const bidsRefreshMs = 10_000;

function usePublicBids(txids: readonly string[]): Bids {
  const session = usePublicSession();
  const query = useQuery({
    queryKey: ['bmm', 'bids', ...txids],
    queryFn: async () => bidsByTxid((await session.bmm.getBids({ txids: txids.map(txidBytes) })).bids),
    enabled: txids.length > 0,
    placeholderData: keepPreviousData,
    refetchInterval: bidsRefreshMs,
  });
  return { bids: query.data ?? noBids.bids, error: query.error ? readError(query.error) : null };
}

/** The block bids among txids, by explorer txid. Node mode has no bid index. */
export const useBids: (txids: readonly string[]) => Bids = publicMode ? usePublicBids : () => noBids;


function useBlockBids(bid: ShownBid) {
  const session = usePublicSession();
  const query = useQuery({
    queryKey: ['bmm', 'block', bid.slot, bid.targetHeight],
    queryFn: async () => (await session.bmm.listBids({ slot: bid.slot, targetHeight: bid.targetHeight })).bids,
    refetchInterval: bidsRefreshMs,
  });
  return { bids: query.data ?? [], error: query.error ? readError(query.error) : null };
}

/** A block bid in the latest transactions. blockText shows under the fee rate of a won bid. */
export function BidRow({
  bid,
  time,
  now,
  blockText,
  onClick,
}: {
  bid: ShownBid;
  time: Date;
  now: Date;
  blockText: string;
  onClick: () => void;
}) {
  const { chainName } = useSidechains();
  return (
    <div className={cx('shrink-0', bid.status === BidStatus.LOST && 'opacity-55')}>
      <Row
        leading={<IconCircle icon={slotIconName(bid.slot)} className={slotTint(bid.slot)} />}
        title={bidRowTitle(chainName(bid.slot))}
        subtitle={eventTime(time, now)}
        trailing={<Amount value={bidFeeRate(bid)} detail={bidRowStatus(bid) ?? blockText} />}
        onClick={onClick}
      />
    </div>
  );
}

/** One block bid: its state, how bids work, the bids for its block and its details. */
export function BidPanel({
  bid: opened,
  onBack,
  onClose,
  onOpen,
}: {
  bid: ShownBid;
  onBack: () => void;
  onClose: () => void;
  onOpen: (bid: ShownBid) => void;
}) {
  const { chainName } = useSidechains();
  const money = useMoney();
  const block = useBlockBids(opened);
  const entries = bidEntries(block.bids, opened);
  const bid = entries.find((e) => e.current)?.bid ?? opened;
  const sidechain = chainName(bid.slot);
  const explainer = bidExplainer(bid, sidechain, winningBid(block.bids), money.coin);
  const txid = txidHex(bid.txid);
  const now = new Date();
  const firstSeen = bid.firstSeen ? new Date(Number(bid.firstSeen.seconds) * 1000) : null;
  return (
    <Panel title={bmmCopy.sheetTitle} onBack={onBack} onClose={onClose}>
      <div className="flex flex-col pt-1">
        <IconCircle icon={slotIconName(bid.slot)} size={56} className={slotTint(bid.slot)} />
        <h3 className="mt-5 line-clamp-2 text-[28px] leading-[1.25]">{bidHeroTitle(bid, sidechain)}</h3>
        <div className="mt-1 text-[16px] leading-[1.25] text-ink-2">{bidHeroSubtitle(bid)}</div>
        {explainer && (
          <section className="mt-5 rounded-[14px] bg-canvas p-4">
            <h4 className="text-[16px] leading-[1.25] font-medium">{bmmCopy.explainerHeading}</h4>
            <p className="mt-2 text-[14px] leading-[1.35] whitespace-pre-line">{explainer}</p>
          </section>
        )}
        <GroupTitle>{bidsHeading(bid, sidechain)}</GroupTitle>
        <CardError error={block.error} />
        {entries.map((e) => (
          <div key={txidHex(e.bid.txid)} className={cx('shrink-0', e.faded && 'opacity-55')}>
            <Row
              title={e.label}
              subtitle={shortId(txidHex(e.bid.txid))}
              trailing={<Amount value={bidFeeRate(e.bid)} detail={e.status} />}
              onClick={e.current ? null : () => onOpen(e.bid)}
              dim={false}
            />
          </div>
        ))}
        <div className="mt-4 flex flex-col">
          <ValueRow label={bmmCopy.detailSidechain} value={`${sidechain} · slot ${bid.slot}`} />
          <ValueRow label={bmmCopy.detailSidechainBlock} value={shortId(toHex(bid.sidechainBlockHash))} title={toHex(bid.sidechainBlockHash)} />
          <ValueRow label={bmmCopy.detailFeeRate} value={bidFeeRate(bid)} />
          {firstSeen && <ValueRow label={bmmCopy.detailFirstSeen} value={timeAgo(firstSeen, now)} />}
          <TxidRow txid={txid} label={bmmCopy.detailTxid} />
        </div>
      </div>
    </Panel>
  );
}
