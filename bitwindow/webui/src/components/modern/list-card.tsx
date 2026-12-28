'use client';

import { isValidElement, type ReactNode, useState } from 'react';
import { Field } from '@/components/modern/field';
import { MenuButton, type MenuItem, type Pill } from '@/components/modern/page';
import { CardError, Empty, FilterPill, RoundButton, SkeletonRows } from '@/components/modern/parts';

/** A card with a large title, round buttons, a search, filters and rows: the list of an Activity page. */
export function SearchListCard({
  title,
  query,
  onQuery,
  searchHint,
  actions,
  filter,
  pills = [],
  loading,
  error,
  empty,
  note,
  children,
}: {
  title: string;
  query: string;
  onQuery: (query: string) => void;
  searchHint: string;
  /** Round buttons before the search button. */
  actions?: ReactNode;
  /** The items of the filter button. */
  filter: MenuItem[];
  pills?: Pill[];
  /** Non-null shows skeleton rows with this label. */
  loading?: string | null;
  error?: string | null;
  /** Shows in place of the rows while there are none. */
  empty: string;
  /** What the list leaves out, under the rows. */
  note?: ReactNode;
  children: ReactNode[];
}) {
  const [searching, setSearching] = useState(query !== '');
  return (
    <section aria-label={title} className="rounded-[20px] bg-surface p-5">
      <div className="flex items-center gap-2">
        <h1 className="min-w-0 flex-1 truncate text-[28px] leading-[1.25]">{title}</h1>
        {actions}
        <RoundButton
          icon="search"
          label="Search"
          onCard
          onClick={() => {
            if (searching) {
              onQuery('');
            }
            setSearching(!searching);
          }}
        />
        <MenuButton icon="menu" label="Filter" items={filter} onCard />
      </div>
      {searching && (
        <div className="pt-3">
          <Field value={query} onChange={onQuery} placeholder={searchHint} autoFocus />
        </div>
      )}
      {pills.length > 0 && (
        <div className="flex flex-wrap gap-2 pt-3">
          {pills.map((p) => (
            <FilterPill key={p.label} label={p.label} onClear={p.onClear} onCard />
          ))}
        </div>
      )}
      <div className="pt-2">
        <CardError error={error} />
        {loading ? (
          <SkeletonRows label={loading} />
        ) : children.length === 0 ? (
          <Empty>{empty}</Empty>
        ) : (
          <ul aria-label={title} className="flex flex-col">
            {children.map((child, i) => (
              <li key={isValidElement(child) && child.key !== null ? child.key : i}>{child}</li>
            ))}
          </ul>
        )}
        {note && <div className="py-2 text-center text-[14px]">{note}</div>}
      </div>
    </section>
  );
}
