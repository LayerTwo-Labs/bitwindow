'use client';

import { timestampDate } from '@bufbuild/protobuf/wkt';
import { keepPreviousData, useQuery } from '@tanstack/react-query';
import { useEffect, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { copyIcon, copyLabel, useCopy } from '@/components/modern/copy';
import { useDatePicker } from '@/components/modern/date-pick';
import { Field } from '@/components/modern/field';
import { ListCard, type MenuItem, Panel, type Pill, ToolPage } from '@/components/modern/page';
import {
  Amount,
  Button,
  Card,
  CardError,
  Empty,
  FactRow,
  FormError,
  GroupTitle,
  Link,
  Note,
  RoundButton,
  Row,
  SkeletonRows,
  SumRow,
} from '@/components/modern/parts';
import { useNotifyTx } from '@/components/notifications';
import { TransactionDialog } from '@/components/transaction-dialog';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { MiscService, type OPReturn } from '@/gen/misc/v1/misc_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useAppRouter } from '@/lib/app-router';
import { explorerTxUrl } from '@/lib/checks';
import { formatClock, formatDay, formatTime, groupThousands, shortId } from '@/lib/format';
import {
  dayStart,
  dayValue,
  defaultGraffitiSort,
  type GraffitiColumn,
  graffitiAmountSats,
  graffitiFeeRate,
  graffitiRequest,
  nextGraffitiSort,
  opReturnHex,
} from '@/lib/graffiti';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import type { Sort } from '@/lib/sidechain-admin';
import { useStream } from '@/lib/stream';
import { useMoney } from '@/lib/unit';

const graffitiKeys = {
  list: (request: unknown) => ['tools-graffiti', 'list', request],
  networks: ['tools-graffiti', 'networks'],
};

const searchDelayMs = 300;

/** The OP_RETURN rows for the filter. A new block or a new pending OP_RETURN reads them again. */
function useGraffiti(search: string, from: string, to: string, sort: Sort<GraffitiColumn>) {
  const misc = useBitwindowdClient(MiscService);
  const request = graffitiRequest({ search, from, to, sort });
  const query = useQuery({
    queryKey: graffitiKeys.list({ search, from, to, sort }),
    queryFn: async () => (await misc.listOPReturn(request)).opReturns,
    placeholderData: keepPreviousData,
  });
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const seen = useRef<string | null>(null);
  useStream(
    (signal) => bitwindowd.watchSyncInfo({}, { signal }),
    (frame) => {
      if (!frame.info) {
        return;
      }
      const state = `${frame.info.tipBlockHash}/${frame.info.pendingOpReturnState}`;
      const first = seen.current === null;
      if (state === seen.current) {
        return;
      }
      seen.current = state;
      if (!first) {
        void query.refetch();
      }
    },
  );
  return query;
}

const sorts: { column: GraffitiColumn; label: string }[] = [
  { column: 'time', label: 'Time' },
  { column: 'height', label: 'Height' },
  { column: 'fee', label: 'Fee' },
  { column: 'txid', label: 'TXID' },
  { column: 'message', label: 'Message' },
];

const graffitiPath = '/graffiti';

/** The clock time for a time of today, else the day. */
function shortTime(date: Date): string {
  return date.toDateString() === new Date().toDateString() ? formatClock(date) : formatDay(date);
}

function GraffitiRow({ entry, onClick }: { entry: OPReturn; onClick: () => void }) {
  return (
    <Row
      icon="iconPen"
      accent={!entry.height}
      title={entry.message.replaceAll('\n', ' ')}
      subtitle={entry.height ? `Block ${groupThousands(entry.height)}` : 'In mempool'}
      trailing={<Amount value={entry.createTime ? shortTime(timestampDate(entry.createTime)) : ''} />}
      chevron
      onClick={onClick}
    />
  );
}

type Shown = { kind: 'entry'; id: bigint; writing: boolean } | { kind: 'new' };

/** The texts that people wrote on the chain, with a search and a date filter. */
export function GraffitiPage() {
  const [searchText, setSearchText] = useState('');
  const [search, setSearch] = useState('');
  const [from, setFrom] = useState('');
  const [to, setTo] = useState('');
  const [sort, setSort] = useState<Sort<GraffitiColumn>>(defaultGraffitiSort);
  const [shown, setShown] = useState<Shown | null>(null);
  const [txid, setTxid] = useState<string | null>(null);
  const list = useGraffiti(search, from, to, sort);
  const today = dayValue(new Date());
  const fromPicker = useDatePicker({ label: 'From', value: from, max: to || today, onChange: setFrom });
  const toPicker = useDatePicker({ label: 'To', value: to, min: from || undefined, max: today, onChange: setTo });

  useEffect(() => {
    const timer = setTimeout(() => setSearch(searchText.trim()), searchDelayMs);
    return () => clearTimeout(timer);
  }, [searchText]);

  const entries = list.data ?? [];
  const close = () => setShown(null);
  const filter: MenuItem[] = [
    { label: 'From Date', onSelect: fromPicker.open },
    { label: 'To Date', onSelect: toPicker.open },
    ...sorts.map(({ column, label }) => ({
      label: column === sort.column ? `Sort by ${label} ${sort.ascending ? '↑' : '↓'}` : `Sort by ${label}`,
      checked: column === sort.column,
      onSelect: () => setSort(nextGraffitiSort(sort, column)),
    })),
  ];
  const pills: Pill[] = [
    ...(from ? [{ label: `From ${formatDay(dayStart(from))}`, onClear: () => setFrom('') }] : []),
    ...(to ? [{ label: `To ${formatDay(dayStart(to))}`, onClear: () => setTo('') }] : []),
  ];

  const entry = shown?.kind === 'entry' ? (entries.find((e) => e.id === shown.id) ?? null) : null;
  const panel =
    shown?.kind === 'new' ? (
      <NewGraffitiPanel onSent={() => void list.refetch()} onClose={close} />
    ) : shown?.kind === 'entry' && shown.writing ? (
      <NewGraffitiPanel onSent={() => void list.refetch()} onBack={() => setShown({ ...shown, writing: false })} onClose={close} />
    ) : entry ? (
      <GraffitiPanel
        key={`${entry.id}`}
        entry={entry}
        onNew={() => setShown({ kind: 'entry', id: entry.id, writing: true })}
        onTransaction={setTxid}
        onClose={close}
      />
    ) : undefined;

  return (
    <ToolPage
      title="Graffiti"
      search={{ query: searchText, onQuery: setSearchText, placeholder: 'Search by message or txid...' }}
      filter={filter}
      pills={pills}
      actions={<RoundButton icon="plus" label="New Graffiti" onClick={() => setShown({ kind: 'new' })} />}
      panel={panel}
    >
      {fromPicker.input}
      {toPicker.input}
      <ListCard
        title="Graffiti"
        error={list.error ? errorText(list.error) : null}
        loading={list.isPending ? 'Reading the graffiti..' : null}
        empty="No graffiti found"
      >
        {entries.map((e) => (
          <GraffitiRow
            key={`${e.id}`}
            entry={e}
            onClick={() => setShown(entry?.id === e.id ? null : { kind: 'entry', id: e.id, writing: false })}
          />
        ))}
      </ListCard>
      {txid && <TransactionDialog txid={txid} onClose={() => setTxid(null)} />}
    </ToolPage>
  );
}

/** The newest graffiti, for the home page. */
export function GraffitiCard() {
  const router = useAppRouter();
  const list = useGraffiti('', '', '', defaultGraffitiSort);
  const entries = list.data ?? [];
  return (
    <Card title="Graffiti" trailing={<Link label="See All ›" onClick={() => router.push(graffitiPath)} />}>
      <CardError error={list.error ? errorText(list.error) : null} />
      {list.isPending ? <SkeletonRows label="Reading the graffiti.." /> : entries.length === 0 && <Empty>No graffiti found</Empty>}
      {entries.slice(0, 5).map((e) => (
        <GraffitiRow key={`${e.id}`} entry={e} onClick={() => router.push(graffitiPath)} />
      ))}
    </Card>
  );
}

function GraffitiPanel({
  entry,
  onNew,
  onTransaction,
  onClose,
}: {
  entry: OPReturn;
  onNew: () => void;
  onTransaction: (txid: string) => void;
  onClose: () => void;
}) {
  const { coin } = useMoney();
  const { copy, error, copied } = useCopy();
  return (
    <Panel title="Graffiti" onClose={onClose} footer={<Button label="New Graffiti" onClick={onNew} />}>
      <p className="text-[22px] leading-[1.25] break-words whitespace-pre-wrap">{entry.message}</p>
      <div className="h-2" />
      <SumRow label="Date" value={entry.createTime ? formatTime(timestampDate(entry.createTime)) : '-'} />
      <SumRow label="Block" value={entry.height ? groupThousands(entry.height) : 'In mempool'} />
      {entry.feeSats !== 0n && <SumRow label="Fee" value={coin(entry.feeSats)} />}
      <SumRow label="Transaction" value={<button type="button" onClick={() => copy(entry.txid)} className="hover:text-accent">{shortId(entry.txid)}</button>} />
      <CardError error={error} />
      <GroupTitle>Other Actions</GroupTitle>
      <Row icon={copyIcon(copied === entry.message)} title={copyLabel(copied === entry.message, 'Copy Message')} onClick={() => copy(entry.message)} />
      <Row icon="arrowRightLeft" title="Show Transaction" onClick={() => onTransaction(entry.txid)} />
    </Panel>
  );
}

/** Writes a text and broadcasts it to the chain. */
function NewGraffitiPanel({ onSent, onBack, onClose }: { onSent: () => void; onBack?: () => void; onClose: () => void }) {
  const wallet = useClient(WalletManagerService);
  const conf = useClient(BitcoinConfService);
  const notifyTx = useNotifyTx();
  const networks = useQuery({ queryKey: graffitiKeys.networks, queryFn: () => conf.listNetworks({}) });
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [txid, setTxid] = useState<string | null>(null);
  const edits = useRef(0);
  const current = networks.data?.networks.find((n) => n.isCurrent);

  const change = (value: string) => {
    edits.current++;
    setMessage(value);
    setError(null);
    setTxid(null);
  };

  const broadcast = async () => {
    const sentAt = edits.current;
    setBusy(true);
    setError(null);
    setTxid(null);
    try {
      const address = (await wallet.getNewAddress({ fresh: true })).address;
      const res = await wallet.sendTransaction({
        destinations: { [address]: graffitiAmountSats },
        opReturnHex: opReturnHex(message),
        feeRateSatPerVbyte: graffitiFeeRate,
      });
      setTxid(res.txid);
      notifyTx('Graffiti broadcast', res.txid, 'success');
      onSent();
      if (edits.current === sentAt) {
        setMessage('');
      }
    } catch (err) {
      setError(`Could not broadcast graffiti: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Panel
      title="New Graffiti"
      onClose={onClose}
      onBack={onBack}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <Button label="Broadcast" loading={busy} onClick={message === '' ? null : () => void broadcast()} />
        </>
      }
    >
      <Field label="Message" value={message} onChange={change} placeholder="Enter a message" lines={4} />
      {txid ? (
        <div role="status">
          <FactRow
            icon="check"
            title="Graffiti broadcast"
            trailing={
              current && (
                <a
                  href={explorerTxUrl(txid, current.network, current.explorerHost)}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="shrink-0 py-1.5 text-[14px] font-medium whitespace-nowrap hover:text-accent"
                >
                  View Transaction
                </a>
              )
            }
          />
        </div>
      ) : (
        <Note>Write whatever you want and broadcast it to the blockchain</Note>
      )}
    </Panel>
  );
}
