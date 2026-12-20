'use client';

import { useMemo, useState, type ReactNode } from 'react';
import { CaretDownIcon, SearchIcon } from '@/components/icons';
import { Button, Card, InlineError, Menu, RowMenu, StatusCell, copyText, cx } from '@/components/ui';
import { downloadCsv, toCsv } from '@/lib/csv';
import { formatClock, formatDay, formatSignedCoin, shortId } from '@/lib/format';
import { inPeriod, periods, type Period, type Tone } from '@/lib/l1';
import { usePhone } from '@/lib/phone';

export type TxRow = {
  txid: string;
  title: string;
  tone: Tone;
  status: string;
  statusDetail: string;
  address: string;
  addressText: string;
  time: Date | null;
  netSats: bigint;
  /** More text the search matches, such as a label. */
  search?: string;
  /** The address label and the note. Rows with them add Label and Note columns to the CSV. */
  notes?: { label: string; note: string };
  /** More row menu items after Copy TXID. */
  menu?: { label: string; onSelect: () => void }[];
};

const desktopColumns = 'grid grid-cols-[minmax(160px,1fr)_156px_166px_110px_114px_30px] items-center';

/** The phone keeps the date, the status and the amount, as the Flutter phone table does. */
const phoneColumns = 'grid grid-cols-[88px_minmax(0,1fr)_112px_30px] items-center';

export function TxTable({
  rows,
  unit,
  loading,
  error,
  warning = null,
  selected,
  onSelect,
  csvName,
}: {
  rows: TxRow[];
  unit: string;
  loading: boolean;
  error: string | null;
  /** A failed read that leaves the rows in place. */
  warning?: string | null;
  selected: string | null;
  onSelect: (txid: string | null) => void;
  csvName: string;
}) {
  const [search, setSearch] = useState('');
  const [period, setPeriod] = useState<Period>('all');
  const [now] = useState(() => new Date());
  const phone = usePhone();
  const columns = phone ? phoneColumns : desktopColumns;

  const shown = useMemo(() => {
    const needle = search.trim().toLowerCase();
    return rows.filter((row) => {
      if (row.time && !inPeriod(row.time, period, now)) {
        return false;
      }
      if (!needle) {
        return true;
      }
      return [row.txid, row.title, row.address, row.addressText, row.search ?? '', formatSignedCoin(row.netSats)]
        .join(' ')
        .toLowerCase()
        .includes(needle);
    });
  }, [rows, search, period, now]);

  const exportCsv = () => {
    const withNotes = shown.some((row) => row.notes);
    downloadCsv(
      csvName,
      toCsv(
        ['Date', 'Transaction', 'Status', 'Address', `Amount (${unit})`, 'TXID', ...(withNotes ? ['Label', 'Note'] : [])],
        shown.map((row) => [
          row.time ? row.time.toISOString() : '',
          row.title,
          row.status,
          row.address,
          formatSignedCoin(row.netSats),
          row.txid,
          ...(withNotes ? [row.notes?.label ?? '', row.notes?.note ?? ''] : []),
        ]),
      ),
    );
  };

  let body: ReactNode;
  if (error) {
    body = (
      <div className="px-[18px] py-4">
        <InlineError>{error}</InlineError>
      </div>
    );
  } else if (loading) {
    body = <div className="px-[18px] py-4 text-ink-2">Loading transactions</div>;
  } else if (shown.length === 0) {
    body = (
      <div className="px-[18px] py-4 text-ink-2">
        {rows.length === 0 ? 'No transactions yet' : 'No transaction matches'}
      </div>
    );
  } else {
    body = shown.map((row) => (
      <div
        key={row.txid}
        role="row"
        aria-selected={row.txid === selected}
        tabIndex={0}
        onClick={() => onSelect(row.txid === selected ? null : row.txid)}
        onKeyDown={(e) => {
          if (e.key === 'Enter' || e.key === ' ') {
            e.preventDefault();
            onSelect(row.txid === selected ? null : row.txid);
          }
        }}
        className={cx(
          columns,
          'mx-2 h-[55px] shrink-0 cursor-pointer border-b border-sunken px-[10px] outline-none',
          row.txid === selected ? 'bg-sunken' : 'hover:bg-canvas focus-visible:bg-canvas',
        )}
      >
        {!phone && (
          <div className="flex min-w-0 flex-col pr-3">
            <span className="truncate text-[13px] font-semibold">{row.title}</span>
            <span className="truncate text-[12px] text-ink-2">{shortId(row.txid)}</span>
          </div>
        )}
        {phone && <TxDate time={row.time} />}
        <StatusCell tone={row.tone} label={row.status} detail={row.statusDetail} />
        {!phone && (
          <>
            <div className="truncate pr-3 text-[13px]" title={row.address}>
              {row.addressText}
            </div>
            <TxDate time={row.time} />
          </>
        )}
        <div className="flex min-w-0 flex-col items-end">
          <span className={cx('text-right text-[13px] font-semibold [overflow-wrap:anywhere]', row.netSats > 0n && 'text-positive')}>
            {formatSignedCoin(row.netSats)}
          </span>
          {!phone && <span className="text-[12px] text-ink-2">{unit}</span>}
        </div>
        <RowMenu
          label="Transaction menu"
          items={[{ label: 'Copy TXID', onSelect: () => void copyText(row.txid) }, ...(row.menu ?? [])]}
        />
      </div>
    ));
  }

  return (
    <Card className="flex min-h-0 min-w-0 flex-1 flex-col max-sm:min-h-[440px]">
      <div className="flex flex-wrap items-center gap-2 px-4 pt-[14px] pb-[10px]">
        <h2 className="flex-1 text-[16px] font-semibold">Transactions</h2>
        <label className="order-last flex h-8 w-full items-center sm:order-none sm:w-[240px] gap-2 rounded-control bg-sunken px-[10px] text-ink-2">
          <SearchIcon size={14} />
          <input
            aria-label="Search transactions"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="Search txid, address, note"
            spellCheck={false}
            className="min-w-0 flex-1 bg-transparent text-[16px] text-ink outline-none sm:text-[13px]"
          />
        </label>
        <Menu
          items={periods.map((p) => ({ label: p.label, checked: p.value === period, onSelect: () => setPeriod(p.value) }))}
          trigger={(toggle) => (
            <button
              type="button"
              onClick={toggle}
              className="flex h-8 items-center gap-1.5 rounded-control bg-sunken px-[10px] text-[13px] font-semibold"
            >
              {periods.find((p) => p.value === period)?.label}
              <CaretDownIcon size={12} className="text-ink-2" />
            </button>
          )}
        />
        <Button variant="ghost" className="h-8 px-3" onClick={exportCsv} disabled={shown.length === 0}>
          Export CSV
        </Button>
      </div>
      {warning && (
        <div className="px-4 pb-2">
          <InlineError>{warning}</InlineError>
        </div>
      )}
      <div role="table" className="flex min-h-0 flex-1 flex-col overflow-auto pb-2">
        <div
          role="row"
          className={cx(columns, 'sticky top-0 z-10 mx-2 h-[30px] shrink-0 border-b border-sunken bg-surface px-[10px] text-[12px] text-ink-2')}
        >
          {phone ? (
            <>
              <span>Date</span>
              <span>Status</span>
            </>
          ) : (
            <>
              <span>Transaction</span>
              <span>Status</span>
              <span>Address</span>
              <span>Date</span>
            </>
          )}
          <span className="text-right">Amount</span>
          <span />
        </div>
        {body}
      </div>
    </Card>
  );
}

function TxDate({ time }: { time: Date | null }) {
  return (
    <div className="flex flex-col">
      {time ? (
        <>
          <span className="text-[13px]">{formatDay(time)}</span>
          <span className="text-[12px] text-ink-2">{formatClock(time)}</span>
        </>
      ) : (
        <span className="text-[13px] text-ink-2">-</span>
      )}
    </div>
  );
}
