import { create, type MessageInitShape } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { describe, expect, it } from 'vitest';
import {
  MultisigGroupSchema,
  type MultisigTransaction,
  MultisigTransactionSchema,
  TxStatus,
  TxType,
} from '@/gen/multisig/v1/multisig_pb';
import { MultisigHistoryTxSchema, MultisigUtxoSchema } from '@/gen/multisiglounge/v1/multisiglounge_pb';
import { formatDay } from '@/lib/format';
import {
  applyChanges,
  canSign,
  cleanupPsbtFromGroup,
  decodeIndexedGroup,
  draftStatus,
  groupIdFor,
  groupLine,
  isDraft,
  isValidXpub,
  isWalletGeneratedPath,
  mergeHistory,
  parameterError,
  parseKeyFile,
  parsePsbtExport,
  psbtExport,
  recipientLines,
  recordSlots,
  sortGroups,
  sortTransactions,
  spendableCoins,
  storePsbtInGroup,
  transactionIdFor,
  txStatusText,
  txWaits,
  uniqueKeyName,
  withStatus,
} from '@/lib/multisig';

const xA = `tpubA${'a'.repeat(100)}`;
const xB = `tpubB${'b'.repeat(100)}`;
const txA = 'a'.repeat(64);
const txB = 'b'.repeat(64);

const group = create(MultisigGroupSchema, {
  id: 'abc123',
  name: 'Vault',
  m: 2,
  n: 2,
  keys: [
    { owner: 'MyKey0', xpub: xA, derivationPath: "m/84'/1'/8000'", isWallet: true },
    { owner: 'ExtKey1', xpub: xB, derivationPath: "m/84'/1'/0'" },
  ],
  transactionIds: ['T1'],
});

function draft(extra: Omit<MessageInitShape<typeof MultisigTransactionSchema>, '$typeName'> = {}): MultisigTransaction {
  return create(MultisigTransactionSchema, {
    id: 'T1',
    groupId: group.id,
    initialPsbt: 'P0',
    keyPsbts: [
      { keyId: xA, psbt: 'P0' },
      { keyId: xB, psbt: 'P0' },
    ],
    status: TxStatus.NEEDS_SIGNATURES,
    type: TxType.WITHDRAWAL,
    destination: 'bcrt1qdest',
    amount: 0.5,
    inputs: [{ txid: txA, vout: 0 }],
    created: timestampFromDate(new Date(2026, 11, 1)),
    requiredSignatures: 2,
    ...extra,
  });
}

describe('multisig ids', () => {
  it('matches the Flutter group id and draft id', () => {
    expect(groupIdFor([xB, xA])).toBe('9aa379');
    expect(transactionIdFor('cHNidP8', 'bcrt1qdest')).toBe('42CD8E57');
  });
});

describe('multisig parameters', () => {
  it('writes the Flutter errors in order', () => {
    expect(parameterError('2', '3')).toBeNull();
    expect(parameterError('x', '3')).toBe('Please enter valid numbers');
    expect(parameterError('4', '3')).toBe('Required signatures (m) must be less than or equal to total keys (n)');
    expect(parameterError('0', '3')).toBe('Required signatures must be at least 1');
    expect(parameterError('16', '16')).toBe('Required signatures cannot exceed 15');
    expect(parameterError('2', '16')).toBe('Total keys cannot exceed 15');
  });

  it('checks xpubs and wallet paths', () => {
    expect(isValidXpub(xA, 'regtest')).toBe(true);
    expect(isValidXpub(xA, 'mainnet')).toBe(false);
    expect(isValidXpub(`xpub${'0'.repeat(100)}`, 'ecash')).toBe(false);
    expect(isWalletGeneratedPath("m/84'/1'/8000'")).toBe(true);
    expect(isWalletGeneratedPath("m/84'/1'/0'")).toBe(false);
    expect(uniqueKeyName(['MyKey0', 'MyKey1'])).toBe('MyKey2');
    expect(uniqueKeyName(['MyKey0'], 'ExtKey')).toBe('ExtKey0');
  });

  it('reads the key file fallbacks', () => {
    expect(parseKeyFile('{"name":"Bob","extended_public_key":"tpubX","derivation_path":"m/1","master_fingerprint":"f","origin":"1"}')).toEqual({
      owner: 'Bob',
      xpub: 'tpubX',
      path: 'm/1',
      fingerprint: 'f',
      originPath: '1',
    });
    expect(() => parseKeyFile('{"owner":"x"}')).toThrow('Key file missing required field');
    expect(() => parseKeyFile('nope')).toThrow('Invalid conf file format: File must be valid JSON');
  });
});

describe('multisig PSBT files', () => {
  it('writes and reads an export', () => {
    const now = new Date(Date.UTC(2026, 11, 17, 10));
    const file = psbtExport(draft(), 'P0', 'Initial', false, true, now);
    expect(file.name).toBe(`psbt_unsigned_T1_${now.getTime()}_Initial.json`);
    expect(JSON.parse(file.json)).toEqual({
      transaction_id: 'T1',
      psbt: 'P0',
      is_signed: false,
      key_owner: 'Initial',
      is_initial: true,
      exported_at: '2026-12-17T10:00:00.000Z',
    });
    expect(parsePsbtExport(file.json)).toMatchObject({ transactionId: 'T1', psbt: 'P0', isSigned: false, keyOwner: 'Initial' });
    expect(() => parsePsbtExport('{"psbt":"x"}')).toThrow('Invalid JSON format: Invalid PSBT export format');
  });
});

describe('multisig OP_RETURN', () => {
  const meta = (flags: number) => btoa(String.fromCharCode(flags, 0, 0, 0, 0, 0, 0, 0, 0));
  const body = btoa(JSON.stringify({ id: 'abc123', name: 'Vault', m: 2, n: 2, keys: [{ owner: 'A', xpub: xA, path: 'm/1' }] }));

  it('decodes a plain multisig message', () => {
    const decoded = decodeIndexedGroup(`${meta(0x02)}|${body}`, txA);
    expect(decoded).toMatchObject({ id: 'abc123', name: 'Vault', m: 2, txid: txA, watchWalletName: 'multisig_abc123' });
    expect(decoded.keys[0]).toMatchObject({ owner: 'A', xpub: xA, derivationPath: 'm/1' });
  });

  it('refuses other messages', () => {
    expect(() => decodeIndexedGroup('plain', txA)).toThrow('not a BitDrive transaction');
    expect(() => decodeIndexedGroup(`${meta(0x00)}|${body}`, txA)).toThrow('Transaction is not marked as multisig');
    expect(() => decodeIndexedGroup(`${meta(0x03)}|${body}`, txA)).toThrow('Cannot import encrypted multisig data');
  });
});

describe('multisig drafts', () => {
  it('records a signed PSBT and moves the status', () => {
    const tx = draft();
    const { slots, newlySigned } = recordSlots(tx, group, 'P1', new Set([xA]), new Date());
    expect(newlySigned).toEqual(new Set([xA]));
    expect(slots.map((s) => [s.psbt, s.isSigned])).toEqual([
      ['P1', true],
      ['P0', false],
    ]);
    const recorded = create(MultisigTransactionSchema, { ...tx, keyPsbts: slots });
    expect(draftStatus(recorded, group)).toBe(TxStatus.AWAITING_SIGNED_PSBTS);
    expect(canSign(tx, group)).toBe(true);
    const both = recordSlots(recorded, group, 'P2', new Set([xB]), new Date());
    expect(draftStatus(create(MultisigTransactionSchema, { ...tx, keyPsbts: both.slots }), group)).toBe(TxStatus.READY_TO_COMBINE);
  });

  it('stores and removes the PSBTs on the wallet key', () => {
    const stored = storePsbtInGroup(group, 'T1', new Set([xA]), 'P0', 'P1');
    expect(stored?.keys[0].activePsbts).toEqual({ T1: 'P1' });
    expect(stored?.keys[1].activePsbts).toEqual({});
    expect(storePsbtInGroup(group, 'T9', new Set([xA]), 'P0', 'P1')).toBeNull();
    expect(cleanupPsbtFromGroup(stored ?? group, 'T1')?.keys[0].activePsbts).toEqual({});
  });

  it('refuses a status move that the lounge does not allow', () => {
    expect(withStatus(draft(), TxStatus.VOIDED).status).toBe(TxStatus.VOIDED);
    expect(() => withStatus(draft({ status: TxStatus.CONFIRMED }), TxStatus.VOIDED)).toThrow(
      'Invalid status transition from Confirmed to Voided',
    );
  });

  it('holds the coins of open drafts', () => {
    const coins = [
      create(MultisigUtxoSchema, { txid: txA, vout: 0, amountSats: 50_000_000n, safe: true }),
      create(MultisigUtxoSchema, { txid: txB, vout: 1, amountSats: 20_000_000n, safe: true }),
    ];
    expect(spendableCoins(coins, [draft()])).toMatchObject({ freeSats: 20_000_000n, freeCount: 1, heldSats: 50_000_000n });
    expect(spendableCoins(coins, [draft({ txid: txB })]).freeSats).toBe(70_000_000n);
  });

  it('sorts drafts that need signatures first, then the newest', () => {
    const old = draft({ id: 'old', status: TxStatus.CONFIRMED, created: timestampFromDate(new Date(2026, 0, 1)) });
    const recent = draft({ id: 'new', status: TxStatus.BROADCASTED, created: timestampFromDate(new Date(2026, 11, 2)) });
    expect(sortTransactions([old, recent, draft()], 'date', false).map((t) => t.id)).toEqual(['T1', 'new', 'old']);
    expect(sortTransactions([old, recent, draft()], 'date', true).map((t) => t.id)).toEqual(['T1', 'old', 'new']);
  });

  it('writes one Pays line per payee of a spend to many addresses', () => {
    expect(recipientLines(draft(), String)).toEqual([['Destination:', 'bcrt1qdest']]);
    const many = draft({
      payees: [
        { address: 'bcrt1qaaaaaaaaaaaaaaaaaaaa', amountSats: 1n },
        { address: 'bcrt1qbbbbbbbbbbbbbbbbbbbb', amountSats: 2n },
      ],
    });
    expect(recipientLines(many, String)[0]).toEqual(['Pays bcrt1qaa…aaaaaaaa', '1']);
  });
});

describe('Modern multisig rows', () => {
  it('writes the second line of a transaction row', () => {
    expect(txStatusText(draft())).toBe('0 of 2 signatures');
    expect(txStatusText(draft({ status: TxStatus.READY_FOR_BROADCAST }))).toBe('Ready to broadcast');
    expect(txStatusText(draft({ status: TxStatus.CONFIRMED }))).toBe(`Confirmed · ${formatDay(new Date(2026, 11, 1))}`);
    expect(txStatusText(draft({ type: TxType.DEPOSIT, status: TxStatus.CONFIRMED }))).toBe('Deposit · Confirmed');
  });

  it('waits only while not confirmed and not voided', () => {
    expect([TxStatus.NEEDS_SIGNATURES, TxStatus.BROADCASTED, TxStatus.CONFIRMED, TxStatus.VOIDED].map(txWaits)).toEqual([
      true,
      true,
      false,
      false,
    ]);
  });

  it('writes the keys and coins of a group', () => {
    expect(groupLine(2, 3, 4)).toBe('2 of 3 · 4 UTXOs');
    expect(groupLine(3, 5, 1)).toBe('3 of 5 · 1 UTXO');
  });

  it('sorts groups by one column', () => {
    const view = (name: string, balanceSats: bigint) => ({
      group: create(MultisigGroupSchema, { ...group, name }),
      balanceSats,
      pendingSats: 0n,
      utxos: 0,
    });
    const all = [view('B', 1n), view('A', 3n), view('C', 2n)];
    expect(sortGroups(all, 'name', true).map((v) => v.group.name)).toEqual(['A', 'B', 'C']);
    expect(sortGroups(all, 'balance', false).map((v) => v.group.name)).toEqual(['A', 'C', 'B']);
  });
});

describe('multisig history merge', () => {
  const history = (extra: Parameters<typeof create<typeof MultisigHistoryTxSchema>>[1]) =>
    create(MultisigHistoryTxSchema, { time: 1_800_000_000n, confirmations: 1, status: 'broadcasted', ...extra });

  it('adds a deposit row', () => {
    const changed = mergeHistory(group, [], [history({ txid: txB, amountSats: 10_000n, isDeposit: true })]);
    expect(changed).toHaveLength(1);
    expect(changed[0]).toMatchObject({ id: `${txB}:${group.id}`, type: TxType.DEPOSIT, status: TxStatus.BROADCASTED, amount: 0.0001 });
  });

  it('adopts the draft that a cosigner sent', () => {
    const sent = history({
      txid: txB,
      amountSats: 50_000_000n,
      destination: 'bcrt1qdest',
      inputs: [{ txid: txA, vout: 0 }],
      signerKeyIndices: [0, 1],
      status: 'confirmed',
      feeSats: 200n,
    });
    const [adopted] = mergeHistory(group, [draft()], [sent]);
    expect(adopted).toMatchObject({ id: 'T1', txid: txB, status: TxStatus.CONFIRMED, fee: 0.000002 });
    expect(adopted.keyPsbts.every((k) => k.isSigned)).toBe(true);
    expect(isDraft(adopted)).toBe(false);
  });

  it('voids a draft whose coins another transaction spent', () => {
    const other = history({ txid: txB, amountSats: 1n, destination: 'elsewhere', inputs: [{ txid: txA, vout: 0 }] });
    const changed = mergeHistory(group, [draft()], [other]);
    expect(changed.map((t) => [t.id, t.status])).toEqual([
      [`${txB}:${group.id}`, TxStatus.BROADCASTED],
      ['T1', TxStatus.VOIDED],
    ]);
    expect(applyChanges([draft()], changed).map((t) => t.id)).toEqual(['T1', `${txB}:${group.id}`]);
  });

  it('updates the confirmations of a known row', () => {
    const row = draft({ id: 'R', txid: txB, status: TxStatus.BROADCASTED, confirmations: 1 });
    const [updated] = mergeHistory(group, [row], [history({ txid: txB, confirmations: 7, status: 'confirmed' })]);
    expect(updated).toMatchObject({ id: 'R', confirmations: 7, status: TxStatus.CONFIRMED });
    expect(mergeHistory(group, [updated], [history({ txid: txB, confirmations: 7, status: 'confirmed' })])).toEqual([]);
  });
});
