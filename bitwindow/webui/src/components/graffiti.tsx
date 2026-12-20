'use client';

import { timestampDate } from '@bufbuild/protobuf/wkt';
import { keepPreviousData, useQuery } from '@tanstack/react-query';
import { useEffect, useRef, useState } from 'react';
import { type Column, DataTable } from '@/components/data-table';
import { Dialog } from '@/components/dialog';
import { CalendarIcon, CheckCircleIcon, CopyIcon, SearchIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { TextArea, useMoney } from '@/components/news-parts';
import { useNotifyTx } from '@/components/notifications';
import { Button, Card, copyText, cx, IconButton, InlineError, TextInput } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { MiscService, type OPReturn } from '@/gen/misc/v1/misc_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { explorerTxUrl } from '@/lib/checks';
import { formatDay, formatTime, shortId } from '@/lib/format';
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
import { usePhone } from '@/lib/phone';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import type { Sort } from '@/lib/sidechain-admin';
import { useStream } from '@/lib/stream';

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

/** The OP_RETURN Graffiti page. */
export function GraffitiPage() {
  return <GraffitiExplorer className="min-h-0 flex-1" />;
}

/** Browse OP_RETURN data, and write new graffiti. */
export function GraffitiExplorer({ className }: { className?: string }) {
  const phone = usePhone();
  const { coin } = useMoney();
  const [searchText, setSearchText] = useState('');
  const [search, setSearch] = useState('');
  const [from, setFrom] = useState('');
  const [to, setTo] = useState('');
  const [sort, setSort] = useState<Sort<GraffitiColumn>>(defaultGraffitiSort);
  const [writing, setWriting] = useState(false);
  const list = useGraffiti(search, from, to, sort);
  const today = dayValue(new Date());

  useEffect(() => {
    const timer = setTimeout(() => setSearch(searchText.trim()), searchDelayMs);
    return () => clearTimeout(timer);
  }, [searchText]);

  const hasFilters = from !== '' || to !== '' || searchText !== '';
  const clear = () => {
    setSearchText('');
    setSearch('');
    setFrom('');
    setTo('');
  };

  const columns: Column<OPReturn>[] = [
    { key: 'time', label: 'Time', width: phone ? '92px' : '130px', cell: (o) => (o.createTime ? formatTime(timestampDate(o.createTime)) : '-') },
    { key: 'height', label: 'Height', width: phone ? '52px' : '80px', cell: (o) => (o.height ? `${o.height}` : '-') },
    ...(phone
      ? []
      : [
          { key: 'fee', label: 'Fee', width: '150px', cell: (o: OPReturn) => (o.feeSats === 0n ? '-' : coin(o.feeSats)) },
          {
            key: 'txid',
            label: 'TXID',
            width: '150px',
           
            cell: (o: OPReturn) => (
              <span className="flex items-center gap-1">
                <span className="truncate font-mono" title={o.txid}>
                  {shortId(o.txid, 6)}
                </span>
                <IconButton
                  label="Copy TXID"
                  className="h-6 w-6 shrink-0 bg-transparent text-ink-2"
                  onClick={(e) => {
                    e.stopPropagation();
                    void copyText(o.txid);
                  }}
                >
                  <CopyIcon size={12} />
                </IconButton>
              </span>
            ),
          },
        ]),
    {
      key: 'message',
      label: 'Message',
      width: 'minmax(100px,1fr)',
     
      cell: (o) => (
        <span title={o.message} className={cx(phone && 'block whitespace-normal break-words')}>
          {o.message}
        </span>
      ),
    },
  ];

  const dateField = (label: string, value: string, onChange: (value: string) => void, min?: string, max?: string) => (
    <DateField label={label} value={value} onChange={onChange} min={min} max={max} className={phone ? 'min-w-0 flex-1' : 'w-[170px] shrink-0'} />
  );
  const fromField = dateField('From', from, setFrom, undefined, to || today);
  const toField = dateField('To', to, setTo, from || undefined, today);
  const clearButton = hasFilters && (
    <Button variant="ghost" className="shrink-0" onClick={clear}>
      Clear
    </Button>
  );
  const searchField = (
    <TextInput
      aria-label="Search"
      placeholder="Search by message or txid..."
      value={searchText}
      onChange={(e) => setSearchText(e.target.value)}
      leading={<SearchIcon size={16} className="ml-3 shrink-0 text-ink-2" />}
      className="min-w-0 flex-1"
    />
  );

  return (
    <Card className={cx('flex flex-col', className)}>
      <div className="flex items-start gap-3 px-4 pt-[14px] pb-3">
        <div className="flex min-w-0 flex-1 flex-col gap-0.5">
          <h2 className="text-[16px] font-semibold">Graffiti Explorer</h2>
          <p className="text-[13px] text-ink-2">Browse blockchain graffiti and OP_RETURN data</p>
        </div>
        <Button className="shrink-0" onClick={() => setWriting(true)}>
          New Graffiti
        </Button>
      </div>
      <div className="flex flex-col gap-2 px-4 pb-3">
        {phone ? (
          <>
            {searchField}
            <div className="flex items-center gap-2">
              {fromField}
              {toField}
              {clearButton}
            </div>
          </>
        ) : (
          <div className="flex items-center gap-3">
            {searchField}
            {fromField}
            {toField}
            {clearButton}
          </div>
        )}
        <InlineError>{list.error ? errorText(list.error) : null}</InlineError>
      </div>
      <DataTable
        label="Graffiti"
        columns={columns}
        rows={list.data ?? []}
        rowId={(o) => `${o.id}`}
        empty={list.isPending ? 'Loading…' : 'No graffiti found'}
        sort={sort}
        onSort={(column) => setSort(nextGraffitiSort(sort, column as GraffitiColumn))}
        fit
        className="mx-2 min-h-[200px] pb-2"
      />
      {writing && <NewGraffitiDialog onClose={() => setWriting(false)} onSent={() => void list.refetch()} />}
    </Card>
  );
}

/** The label or the picked day over a native date input, so an empty field shows its label on each browser. */
function DateField({
  label,
  value,
  onChange,
  min,
  max,
  className,
}: {
  label: string;
  value: string;
  onChange: (value: string) => void;
  min?: string;
  max?: string;
  className?: string;
}) {
  return (
    <div className={cx('relative flex h-10 items-center justify-between gap-2 rounded-control bg-sunken px-4 text-[14px]', className)}>
      <span className={cx('truncate', value === '' && 'text-ink-2')}>{value === '' ? label : formatDay(dayStart(value))}</span>
      <CalendarIcon size={16} className="shrink-0 text-ink-2" />
      <input
        aria-label={label}
        type="date"
        value={value}
        min={min}
        max={max}
        onChange={(e) => onChange(e.target.value)}
        onClick={(e) => e.currentTarget.showPicker?.()}
        className="absolute inset-0 h-full w-full cursor-pointer opacity-0"
      />
    </div>
  );
}

function NewGraffitiDialog({ onClose, onSent }: { onClose: () => void; onSent: () => void }) {
  const wallet = useClient(WalletManagerService);
  const conf = useClient(BitcoinConfService);
  const walletPassword = useWalletPassword('graffiti-password');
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
  };

  const broadcast = async () => {
    if (busy || message === '') {
      return;
    }
    const options = walletPassword.take();
    const sentAt = edits.current;
    setBusy(true);
    setError(null);
    setTxid(null);
    try {
      const address = (await wallet.getNewAddress({ fresh: true })).address;
      const res = await wallet.sendTransaction(
        { destinations: { [address]: graffitiAmountSats }, opReturnHex: opReturnHex(message), feeRateSatPerVbyte: graffitiFeeRate },
        options,
      );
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
    <Dialog
      title="New Graffiti"
      subtitle="Write whatever you want and broadcast it to the blockchain"
      onClose={onClose}
      onSubmit={() => void broadcast()}
    >
      <TextArea id="graffiti-message" label="Message" value={message} onChange={change} placeholder="Enter a message" rows={4} />
      {walletPassword.field}
      <InlineError>{error}</InlineError>
      <Button type="submit" busy={busy} disabled={message === ''} className="w-full">
        Broadcast
      </Button>
      {txid && (
        <div role="status" className="flex flex-wrap items-center gap-x-2 gap-y-1 text-[13px]">
          <span className="flex items-center gap-2">
            <CheckCircleIcon size={16} className="text-positive" />
            Graffiti broadcast
          </span>
          {current ? (
            <a
              href={explorerTxUrl(txid, current.network, current.explorerHost)}
              target="_blank"
              rel="noopener noreferrer"
              className="text-accent underline"
            >
              View transaction
            </a>
          ) : null}
          <span className="w-full break-all text-ink-2">{txid}</span>
        </div>
      )}
    </Dialog>
  );
}
