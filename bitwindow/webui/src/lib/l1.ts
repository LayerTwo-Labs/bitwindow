import { confirmationsText } from '@/lib/format';
import type { TransactionEntry } from '@/gen/walletmanager/v1/walletmanager_pb';

export const walletPath = '/wallet';

export type Tone = 'success' | 'warning' | 'info' | 'error' | 'neutral';

export type L1Tx = {
  txid: string;
  netSats: bigint;
  feeSats: bigint;
  confirmations: number;
  maturity: number;
  time: Date;
  blockHeight: number;
  address: string;
  label: string;
  note: string;
  depositSlot: number | null;
  depositAddress: string;
  bmmSlot: number | null;
  mining: boolean;
  abandoned: boolean;
  notInMempool: boolean;
  warning: string;
};

/** One row per transaction from the per-output entries of ListTransactions. */
export function groupTransactions(entries: TransactionEntry[]): L1Tx[] {
  const byTxid = new Map<string, { tx: L1Tx; fee: bigint; sendAddress: string; receiveAddress: string }>();
  for (const entry of entries) {
    if (entry.replacedByTxid || entry.confirmations < 0) {
      continue;
    }
    let item = byTxid.get(entry.txid);
    if (!item) {
      item = {
        tx: {
          txid: entry.txid,
          netSats: 0n,
          feeSats: 0n,
          confirmations: entry.confirmations,
          maturity: entry.maturityConfirmations,
          time: new Date(Number(entry.time || entry.blockTime) * 1000),
          blockHeight: entry.blockHeight,
          address: '',
          label: '',
          note: '',
          depositSlot: null,
          depositAddress: '',
          bmmSlot: null,
          mining: false,
          abandoned: entry.abandoned,
          notInMempool: entry.notInMempool,
          warning: '',
        },
        fee: 0n,
        sendAddress: '',
        receiveAddress: '',
      };
      byTxid.set(entry.txid, item);
    }
    const { tx } = item;
    tx.netSats += entry.amountSats;
    const fee = BigInt(Math.round(Math.abs(entry.fee) * 1e8));
    if (fee > item.fee) {
      item.fee = fee;
    }
    if (entry.category === 'send' && !item.sendAddress) {
      item.sendAddress = entry.address;
    }
    if (entry.category !== 'send' && !item.receiveAddress) {
      item.receiveAddress = entry.address;
    }
    if (entry.category === 'generate' || entry.category === 'immature') {
      tx.mining = true;
    }
    if (entry.label && !tx.label) {
      tx.label = entry.label;
    }
    if (entry.sidechainDeposit) {
      tx.depositSlot = entry.sidechainDeposit.slot;
      tx.depositAddress = entry.sidechainDeposit.destination;
    }
    if (entry.bmmBid) {
      tx.bmmSlot = entry.bmmBid.slot;
    }
    if (entry.warningMessage.trim() && !tx.warning) {
      tx.warning = entry.warningMessage.trim();
    }
    tx.maturity = Math.max(tx.maturity, entry.maturityConfirmations);
  }
  return [...byTxid.values()]
    .map(({ tx, fee, sendAddress, receiveAddress }) => {
      tx.feeSats = fee;
      tx.netSats -= fee;
      tx.address = sendAddress || receiveAddress;
      return tx;
    })
    .sort((a, b) => b.time.getTime() - a.time.getTime());
}

export function isImmature(tx: L1Tx): boolean {
  return tx.mining && tx.maturity > 0 && tx.confirmations < tx.maturity;
}

export function txTitle(tx: L1Tx, chainName: (slot: number) => string): string {
  if (tx.note) {
    return tx.note;
  }
  if (tx.depositSlot !== null) {
    return `Deposit to ${chainName(tx.depositSlot)}`;
  }
  if (tx.bmmSlot !== null) {
    return 'BMM bid';
  }
  if (tx.mining) {
    return 'Mining reward';
  }
  return tx.netSats > 0n ? 'Received' : 'Sent';
}

export function txStatus(tx: L1Tx): { label: string; detail: string; tone: Tone } {
  if (tx.abandoned) {
    return { label: 'Abandoned', detail: '', tone: 'neutral' };
  }
  if (tx.notInMempool) {
    return { label: 'Not in mempool', detail: 'Not in balance', tone: 'error' };
  }
  if (isImmature(tx)) {
    const left = tx.maturity - tx.confirmations;
    return {
      label: `Maturing ${tx.confirmations}/${tx.maturity}`,
      detail: `${left} block${left === 1 ? '' : 's'} left`,
      tone: 'info',
    };
  }
  if (tx.confirmations === 0) {
    return { label: 'Unconfirmed', detail: '0 confirmations', tone: 'warning' };
  }
  return { label: 'Confirmed', detail: confirmationsText(tx.confirmations), tone: 'success' };
}

/** A send of this wallet that no block holds yet can pay a higher fee. */
export function canBumpFee(tx: L1Tx): boolean {
  return tx.confirmations === 0 && !tx.abandoned && !tx.notInMempool && tx.netSats < 0n && tx.bmmSlot === null;
}

export type Period = 'all' | '7d' | '30d' | '90d';

export const periods: { value: Period; label: string; days: number | null }[] = [
  { value: 'all', label: 'All time', days: null },
  { value: '7d', label: 'Last 7 days', days: 7 },
  { value: '30d', label: 'Last 30 days', days: 30 },
  { value: '90d', label: 'Last 90 days', days: 90 },
];

export function inPeriod(time: Date, period: Period, now: Date): boolean {
  const days = periods.find((p) => p.value === period)?.days;
  return days == null || now.getTime() - time.getTime() <= days * 86400_000;
}
