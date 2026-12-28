import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { TransactionEntrySchema } from '@/gen/walletmanager/v1/walletmanager_pb';
import { toCsv } from '@/lib/csv';
import { depositFeeSats } from '@/lib/deposit';
import { canBumpFee, groupTransactions, txStatus, txTitle } from '@/lib/l1';
import { feeChoiceLabel, feeRateLabel, notificationKeepBack, sendFeeTargetLabel, sendFeeTargets, sendTotals } from '@/lib/send';
import { parsePendingBundle } from '@/lib/sidechains';

describe('groupTransactions', () => {
  it('nets a send with change and counts the fee one time', () => {
    const txs = groupTransactions([
      create(TransactionEntrySchema, { txid: 'a', category: 'send', address: 'out', amountSats: -50_000n, fee: -0.00001, time: 100n }),
      create(TransactionEntrySchema, { txid: 'a', category: 'send', address: 'change', amountSats: -20_000n, fee: -0.00001, time: 100n }),
      create(TransactionEntrySchema, { txid: 'a', category: 'receive', address: 'change', amountSats: 20_000n, time: 100n }),
      create(TransactionEntrySchema, { txid: 'b', category: 'receive', address: 'me', amountSats: 7n, confirmations: 3, time: 200n }),
      create(TransactionEntrySchema, { txid: 'c', category: 'send', amountSats: -1n, replacedByTxid: true, time: 300n }),
      create(TransactionEntrySchema, { txid: 'x', category: 'send', amountSats: -5n, fee: -0.001, confirmations: -1, time: 400n }),
    ]);
    expect(txs.map((t) => t.txid)).toEqual(['b', 'a']);
    const send = txs[1];
    expect(send.feeSats).toBe(1000n);
    expect(send.netSats).toBe(-51_000n);
    expect(send.address).toBe('out');
    expect(txTitle(send, () => '')).toBe('Sent');
    expect(txStatus(send).label).toBe('Unconfirmed');
    expect(canBumpFee(send)).toBe(true);
    expect(txStatus(txs[0])).toMatchObject({ label: 'Confirmed', detail: '3 confirmations' });
    expect(canBumpFee(txs[0])).toBe(false);
  });

  it('names deposits and immature rewards', () => {
    const [deposit, reward] = groupTransactions([
      create(TransactionEntrySchema, { txid: 'd', category: 'send', amountSats: -10n, sidechainDeposit: { slot: 9 }, time: 20n }),
      create(TransactionEntrySchema, { txid: 'r', category: 'immature', amountSats: 50n, confirmations: 10, maturityConfirmations: 100, time: 10n }),
    ]);
    expect(txTitle(deposit, (slot) => `Thunder ${slot}`)).toBe('Deposit to Thunder 9');
    expect(txTitle(reward, () => '')).toBe('Mining reward');
    expect(txStatus(reward)).toMatchObject({ label: 'Maturing 10/100', detail: '90 blocks left' });
  });
});

describe('toCsv', () => {
  it('quotes and guards formulas but keeps signed numbers', () => {
    expect(toCsv(['a', 'b'], [['=1+1', '-0.5'], ['x,y', 'say "hi"']])).toBe(
      'a,b\r\n\'=1+1,-0.5\r\n"x,y","say ""hi"""\r\n',
    );
  });
});

describe('deposit', () => {
  it('prices 374 vB', () => {
    expect(depositFeeSats(1)).toBe(374n);
    expect(depositFeeSats(2.5)).toBe(935n);
  });
});

describe('parsePendingBundle', () => {
  it('sums the withdrawals', () => {
    const json = JSON.stringify({
      spend_utxos: [
        [{ Regular: { txid: 't1', vout: 0 } }, { content: { Withdrawal: { value: 9_000_000 } } }],
        [{ Regular: { txid: 't2', vout: 1 } }, { content: { Withdrawal: { value_sats: 1_000, main_fee_sats: 800 } } }],
        [{ Regular: { txid: 't3', vout: 0 } }, { content: { Value: 5 } }],
        [{ Regular: { txid: 't4', vout: 2 } }, { content: { BitcoinWithdrawal: { value_sats: 500, main_fee_sats: 900 } } }],
      ],
    });
    const bundle = parsePendingBundle(json);
    expect(bundle.totalSats).toBe(9_001_500n);
    expect(bundle.count).toBe(3);
    expect([...bundle.txids]).toEqual(['t1', 't2', 't4']);
  });

  it('reads the bundle fixture of the BitWindow server', () => {
    const json = readFileSync(join(process.cwd(), '../server/engines/testdata/thunder_pending_withdrawal_bundle.json'), 'utf8');
    const bundle = parsePendingBundle(json);
    expect(bundle.count).toBe(2);
    expect(bundle.totalSats).toBe(170_000n);
  });

  it('reads no bundle as empty', () => {
    expect(parsePendingBundle('').count).toBe(0);
    expect(parsePendingBundle('null').count).toBe(0);
  });
});

describe('sendTotals', () => {
  it('adds the fee on top', () => {
    expect(sendTotals({ amountSats: 1000n, feeSats: 200n, notificationFeeSats: 0n, feeAdded: true, spendableSats: 5000n })).toEqual({
      notificationSats: 0n,
      youSend: 1200n,
      balanceAfter: 3800n,
    });
  });

  it('keeps a subtracted fee inside the amount', () => {
    expect(sendTotals({ amountSats: 1000n, feeSats: 200n, notificationFeeSats: 0n, feeAdded: false, spendableSats: 5000n }).balanceAfter).toBe(4000n);
  });

  it('counts the BIP47 notification fee and dust', () => {
    expect(sendTotals({ amountSats: 1000n, feeSats: 200n, notificationFeeSats: 300n, feeAdded: true, spendableSats: 5000n })).toEqual({
      notificationSats: 846n,
      youSend: 2046n,
      balanceAfter: 2954n,
    });
  });

  it('knows no balance before the preview', () => {
    expect(sendTotals({ amountSats: 1000n, feeSats: null, notificationFeeSats: 0n, feeAdded: true, spendableSats: 5000n }).balanceAfter).toBeNull();
  });
});

describe('notificationKeepBack', () => {
  it('keeps nothing for a send with no notification', () => {
    expect(notificationKeepBack({ feeIsEstimate: false, notificationFeeSats: 0n })).toBe(0n);
  });

  it('keeps the notification coin back', () => {
    expect(notificationKeepBack({ feeIsEstimate: false, notificationFeeSats: 300n, notificationInput: { amountSats: 9000n } })).toBe(9000n);
  });

  it('keeps fee and dust back for an estimate', () => {
    expect(notificationKeepBack({ feeIsEstimate: true, notificationFeeSats: 300n })).toBe(846n);
  });
});

describe('send fee labels', () => {
  it('names the fee targets and rates as Flutter does', () => {
    expect(sendFeeTargets.map((t) => sendFeeTargetLabel(t))).toEqual(['Next Block', '3 Blocks', '6 Blocks']);
    expect(sendFeeTargetLabel(null)).toBe('Custom');
    expect(feeRateLabel(2, 'sat')).toBe('2 sat/vB');
    expect(feeRateLabel(2.25, 'sat')).toBe('2.3 sat/vB');
    expect(feeChoiceLabel(1, 3, 'szat')).toBe('Next Block · 3 szat/vB');
    expect(feeChoiceLabel(3, null, 'sat')).toBe('3 Blocks');
    expect(feeChoiceLabel(null, 3, 'sat')).toBe('Custom');
  });
});
