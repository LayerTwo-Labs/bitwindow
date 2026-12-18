'use client';

import { type ReactNode, useState } from 'react';
import { RowMenu, cx } from '@/components/ui';
import { nextSort, type Sort, sortRows } from '@/lib/sidechain-admin';

export type Column<T> = {
  key: string;
  label: string;
  /** A CSS grid track, such as "120px" or "minmax(160px,1fr)". */
  width: string;
  cell: (row: T) => ReactNode;
  /** The sort value. A column with none does not sort. */
  sort?: (row: T) => string | number;
  right?: boolean;
};

/** A table with a sticky header. A click on a sortable header sorts by that column. */
export function DataTable<T>({
  label,
  columns,
  rows,
  rowId,
  empty,
  initialSort,
  sort: sortProp,
  onSort,
  selected,
  onSelect,
  menu,
  onNearEnd,
  footer,
  fit,
  className,
}: {
  label: string;
  columns: Column<T>[];
  rows: T[];
  rowId: (row: T) => string;
  empty: ReactNode;
  initialSort?: Sort<string>;
  /** The sort of rows that the caller already sorted. With it, a header click calls onSort. */
  sort?: Sort<string>;
  onSort?: (column: string) => void;
  selected?: string | null;
  onSelect?: (row: T) => void;
  menu?: (row: T) => { label: string; onSelect: () => void }[];
  /** Runs when the user scrolls past 80% of the rows. */
  onNearEnd?: () => void;
  footer?: ReactNode;
  /** Shrinks the 1fr columns to the width of the table, in place of a scroll. */
  fit?: boolean;
  className?: string;
}) {
  const [localSort, setSort] = useState<Sort<string> | null>(initialSort ?? null);
  const sort = onSort ? (sortProp ?? null) : localSort;
  const tracks = [...columns.map((c) => c.width), ...(menu ? ['30px'] : [])].join(' ');
  const grid = 'grid items-center gap-x-3';
  const byColumn = (row: T, key: string) => columns.find((c) => c.key === key)?.sort?.(row) ?? '';
  const shown = sort && !onSort ? sortRows(rows, sort, byColumn) : rows;
  return (
    <div
      role="table"
      aria-label={label}
      className={cx('flex min-h-0 flex-1 flex-col overflow-auto', className)}
      onScroll={
        onNearEnd
          ? (e) => {
              const el = e.currentTarget;
              if (el.scrollTop + el.clientHeight >= el.scrollHeight * 0.8) {
                onNearEnd();
              }
            }
          : undefined
      }
    >
      <div className={cx('flex flex-col', fit ? 'min-w-0' : 'min-w-max')}>
        <div
          role="row"
          style={{ gridTemplateColumns: tracks }}
          className={cx(grid, 'sticky top-0 z-10 h-[30px] border-b border-sunken bg-surface px-[10px] text-[12px] text-ink-2')}
        >
          {columns.map((c) =>
            c.sort || onSort ? (
              <button
                key={c.key}
                type="button"
                role="columnheader"
                aria-sort={sort?.column === c.key ? (sort.ascending ? 'ascending' : 'descending') : 'none'}
                onClick={() => (onSort ? onSort(c.key) : setSort(nextSort(sort ?? { column: c.key, ascending: false }, c.key)))}
                className={cx('truncate text-left hover:text-ink', c.right && 'text-right')}
              >
                {c.label}
                {sort?.column === c.key && (sort.ascending ? ' ↑' : ' ↓')}
              </button>
            ) : (
              <span key={c.key} role="columnheader" className={cx('truncate', c.right && 'text-right')}>
                {c.label}
              </span>
            ),
          )}
          {menu && <span />}
        </div>
        {shown.length === 0 ? (
          <div className="px-[10px] py-4 text-[13px] text-ink-2">{empty}</div>
        ) : (
          shown.map((row) => {
            const id = rowId(row);
            return (
              <div
                key={id}
                role="row"
                aria-selected={onSelect ? id === selected : undefined}
                tabIndex={onSelect ? 0 : undefined}
                style={{ gridTemplateColumns: tracks }}
                onClick={onSelect ? () => onSelect(row) : undefined}
                onKeyDown={
                  onSelect
                    ? (e) => {
                        if (e.key === 'Enter' || e.key === ' ') {
                          e.preventDefault();
                          onSelect(row);
                        }
                      }
                    : undefined
                }
                className={cx(
                  grid,
                  'min-h-[40px] border-b border-sunken px-[10px] py-1 text-[13px] outline-none',
                  onSelect && 'cursor-pointer',
                  onSelect && (id === selected ? 'bg-sunken' : 'hover:bg-canvas focus-visible:bg-canvas'),
                )}
              >
                {columns.map((c) => (
                  <div key={c.key} role="cell" className={cx('min-w-0 truncate', c.right && 'text-right')}>
                    {c.cell(row)}
                  </div>
                ))}
                {menu && <RowCellMenu items={menu(row)} />}
              </div>
            );
          })
        )}
        {footer}
      </div>
    </div>
  );
}

function RowCellMenu({ items }: { items: { label: string; onSelect: () => void }[] }) {
  return items.length === 0 ? <span /> : <RowMenu label="Row menu" items={items} />;
}
