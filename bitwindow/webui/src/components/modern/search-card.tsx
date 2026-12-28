'use client';

import { isValidElement, type ReactNode, useState } from 'react';
import { Field } from '@/components/modern/field';
import { type MenuItem, MenuButton, type Pill } from '@/components/modern/page';
import { CardError, Empty, FilterPill, RoundButton, SkeletonRows } from '@/components/modern/parts';

/** A card of rows with a large title, a search and a filter menu in its head: ModernListCard. */
export function SearchListCard({
  title,
  query,
  onQuery,
  placeholder,
  filter,
  pills = [],
  error,
  loading,
  empty,
  children,
}: {
  title: string;
  query: string;
  onQuery: (query: string) => void;
  placeholder: string;
  filter: MenuItem[];
  pills?: Pill[];
  error?: string | null;
  /** Non-null shows skeleton rows with this label. */
  loading?: string | null;
  /** Shows in place of the rows while there are none. */
  empty: string;
  children: ReactNode[];
}) {
  const [searching, setSearching] = useState(query !== '');
  return (
    <section className="rounded-[20px] bg-surface p-5">
      <div className="flex items-center gap-2">
        <h2 className="min-w-0 flex-1 truncate text-[28px] leading-[1.25]">{title}</h2>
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
          <Field value={query} onChange={onQuery} placeholder={placeholder} autoFocus />
        </div>
      )}
      {pills.length > 0 && (
        <div className="flex flex-wrap gap-2 pt-3">
          {pills.map((p) => (
            <FilterPill key={p.label} label={p.label} onClear={p.onClear} onCard />
          ))}
        </div>
      )}
      <div className="h-2" />
      <CardError error={error} />
      {loading ? (
        <SkeletonRows label={loading} />
      ) : children.length === 0 ? (
        !error && <Empty>{empty}</Empty>
      ) : (
        <ul aria-label={title} className="flex flex-col">
          {children.map((child, i) => (
            <li key={isValidElement(child) && child.key !== null ? child.key : i}>{child}</li>
          ))}
        </ul>
      )}
    </section>
  );
}
