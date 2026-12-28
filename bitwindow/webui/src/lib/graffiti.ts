import type { MessageInitShape } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { type ListOPReturnRequestSchema, OPReturnSort } from '@/gen/misc/v1/misc_pb';
import type { Sort } from '@/lib/sidechain-admin';
import { toHex } from '@/lib/wallet/bytes';

/** The payment to a new address of the own wallet that carries the graffiti. */
export const graffitiAmountSats = 10_000n;
export const graffitiFeeRate = 1;

export type GraffitiColumn = 'time' | 'height' | 'fee' | 'txid' | 'message';

export const defaultGraffitiSort: Sort<GraffitiColumn> = { column: 'time', ascending: false };

const sorts: Record<GraffitiColumn, OPReturnSort> = {
  time: OPReturnSort.OP_RETURN_SORT_TIME,
  height: OPReturnSort.OP_RETURN_SORT_HEIGHT,
  fee: OPReturnSort.OP_RETURN_SORT_FEE,
  txid: OPReturnSort.OP_RETURN_SORT_TXID,
  message: OPReturnSort.OP_RETURN_SORT_MESSAGE,
};

/** A second click on a column turns the order. A new column starts ascending, except time. */
export function nextGraffitiSort(sort: Sort<GraffitiColumn>, column: GraffitiColumn): Sort<GraffitiColumn> {
  return sort.column === column ? { column, ascending: !sort.ascending } : { column, ascending: column !== 'time' };
}

/** The local start of a date input value ("2026-12-18"), plus some days. */
export function dayStart(day: string, plusDays = 0): Date {
  const [year, month, date] = day.split('-').map(Number);
  return new Date(year, month - 1, date + plusDays);
}

/** "2026-12-18" for the local day of the date. */
export function dayValue(date: Date): string {
  const pad = (n: number) => n.toString().padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}

export type GraffitiFilter = { search: string; from: string; to: string; sort: Sort<GraffitiColumn> };

/** The ListOPReturn request. The to day is included. */
export function graffitiRequest(filter: GraffitiFilter): MessageInitShape<typeof ListOPReturnRequestSchema> {
  return {
    search: filter.search.trim(),
    from: filter.from ? timestampFromDate(dayStart(filter.from)) : undefined,
    to: filter.to ? timestampFromDate(dayStart(filter.to, 1)) : undefined,
    sort: sorts[filter.sort.column],
    ascending: filter.sort.ascending,
  };
}

export function opReturnHex(message: string): string {
  return toHex(new TextEncoder().encode(message));
}
