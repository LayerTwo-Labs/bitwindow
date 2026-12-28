import { create } from '@bufbuild/protobuf';
import { timestampDate, timestampFromDate } from '@bufbuild/protobuf/wkt';
import {
  type KeyPSBTStatus,
  KeyPSBTStatusSchema,
  type MultisigGroup,
  MultisigGroupSchema,
  type MultisigKey,
  MultisigKeySchema,
  type MultisigTransaction,
  MultisigTransactionSchema,
  type TxPayee,
  TxPayeeSchema,
  TxStatus,
  TxType,
  UtxoDetailSchema,
} from '@/gen/multisig/v1/multisig_pb';
import {
  type GroupData,
  GroupDataSchema,
  type MultisigGroup as LoungeGroup,
  MultisigGroupSchema as LoungeGroupSchema,
  type MultisigHistoryInput,
  MultisigHistoryInputSchema,
  type MultisigHistoryTx,
  type MultisigUtxo,
} from '@/gen/multisiglounge/v1/multisiglounge_pb';
import { formatDay } from '@/lib/format';
import type { Tone } from '@/lib/l1';
import { sha256, toHex } from '@/lib/sha256';

export const sats = (btc: number): bigint => BigInt(Math.round(btc * 100_000_000));
export const btc = (amount: bigint | number): number => Number(amount) / 100_000_000;

/** Bitcoin mainnet and eCash derive keys under the mainnet parameters. */
export function usesMainnetParams(network: string): boolean {
  return network === 'mainnet' || network === 'ecash';
}

export const coinType = (network: string) => (usesMainnetParams(network) ? "0'" : "1'");

export const statusName: Record<TxStatus, string> = {
  [TxStatus.UNSPECIFIED]: 'Needs Signatures',
  [TxStatus.NEEDS_SIGNATURES]: 'Needs Signatures',
  [TxStatus.AWAITING_SIGNED_PSBTS]: 'Awaiting Signed PSBTs',
  [TxStatus.READY_TO_COMBINE]: 'Ready to Combine',
  [TxStatus.READY_FOR_BROADCAST]: 'Ready to Broadcast',
  [TxStatus.BROADCASTED]: 'Broadcasted',
  [TxStatus.CONFIRMED]: 'Confirmed',
  [TxStatus.COMPLETED]: 'Completed',
  [TxStatus.VOIDED]: 'Voided',
};

export const typeName = (type: TxType) => (type === TxType.WITHDRAWAL ? 'Withdrawal' : 'Deposit');

const needsSigning = (status: TxStatus) =>
  status === TxStatus.NEEDS_SIGNATURES || status === TxStatus.AWAITING_SIGNED_PSBTS || status === TxStatus.UNSPECIFIED;

/** A withdrawal that is not broadcast and not voided. */
export function isDraft(tx: MultisigTransaction): boolean {
  return (
    tx.txid === '' &&
    (needsSigning(tx.status) || tx.status === TxStatus.READY_TO_COMBINE || tx.status === TxStatus.READY_FOR_BROADCAST)
  );
}

export const signatureCount = (tx: MultisigTransaction) => tx.keyPsbts.filter((k) => k.isSigned).length;


/** The status of a draft from its signed key slots. A draft that the wallet signed waits for the other keys. */
export function draftStatus(tx: MultisigTransaction, group: MultisigGroup): TxStatus {
  const signed = new Set(tx.keyPsbts.filter((k) => k.isSigned).map((k) => k.keyId));
  const signedKeys = group.keys.filter((k) => signed.has(k.xpub));
  if (signedKeys.length >= group.m) {
    return tx.status === TxStatus.READY_FOR_BROADCAST ? tx.status : TxStatus.READY_TO_COMBINE;
  }
  return signedKeys.some((k) => k.isWallet) ? TxStatus.AWAITING_SIGNED_PSBTS : TxStatus.NEEDS_SIGNATURES;
}

const validTransitions: Partial<Record<TxStatus, TxStatus[]>> = {
  [TxStatus.NEEDS_SIGNATURES]: [TxStatus.AWAITING_SIGNED_PSBTS, TxStatus.READY_TO_COMBINE, TxStatus.VOIDED],
  [TxStatus.AWAITING_SIGNED_PSBTS]: [TxStatus.READY_TO_COMBINE, TxStatus.VOIDED],
  [TxStatus.READY_TO_COMBINE]: [TxStatus.BROADCASTED, TxStatus.READY_FOR_BROADCAST, TxStatus.VOIDED],
  [TxStatus.READY_FOR_BROADCAST]: [TxStatus.BROADCASTED, TxStatus.VOIDED],
  [TxStatus.BROADCASTED]: [TxStatus.CONFIRMED, TxStatus.VOIDED],
  [TxStatus.CONFIRMED]: [TxStatus.COMPLETED],
};

/** The transaction in a new status. It throws on a transition that the lounge does not allow. */
export function withStatus(
  tx: MultisigTransaction,
  status: TxStatus,
  change: { txid?: string; broadcastTime?: Date } = {},
): MultisigTransaction {
  if (tx.status !== status && !validTransitions[tx.status]?.includes(status)) {
    throw new Error(`Invalid status transition from ${statusName[tx.status]} to ${statusName[status]}`);
  }
  return create(MultisigTransactionSchema, {
    ...tx,
    status,
    txid: change.txid ?? tx.txid,
    broadcastTime: change.broadcastTime ? timestampFromDate(change.broadcastTime) : tx.broadcastTime,
  });
}

export const walletKeys = (group: MultisigGroup) => group.keys.filter((k) => k.isWallet);

/** True when a key of this wallet signed the transaction. */
export function walletHasSigned(tx: MultisigTransaction, group: MultisigGroup): boolean {
  const own = walletKeys(group);
  return tx.keyPsbts.some((kp) => kp.isSigned && own.some((k) => k.xpub === kp.keyId));
}

/** True when a key of this wallet can still sign the transaction. */
export function canSign(tx: MultisigTransaction, group: MultisigGroup): boolean {
  if (!needsSigning(tx.status)) {
    return false;
  }
  const own = walletKeys(group);
  return tx.keyPsbts.some((kp) => !kp.isSigned && kp.psbt !== '' && own.some((k) => k.xpub === kp.keyId));
}

/** The sort columns of the groups, with the label of each. */
export const groupSortLabels = {
  name: 'Name',
  required: 'Keys Required',
  total: 'Total Keys',
  utxos: 'UTXOs',
  txid: 'TXID',
  balance: 'Balance',
  pending: 'Pending',
} as const;
export type GroupSort = keyof typeof groupSortLabels;

/** The sort columns of the transactions, with the label of each. */
export const transactionSortLabels = {
  date: 'Date',
  status: 'Status',
  signatures: 'Signatures',
  type: 'Type',
  confirmations: 'Confirmations',
  amount: 'Amount',
} as const;
export type TransactionSort = keyof typeof transactionSortLabels;

const compare = (a: string | number | bigint, b: string | number | bigint) => (a < b ? -1 : a > b ? 1 : 0);

/** The groups in the order of one column. */
export function sortGroups<T extends { group: MultisigGroup; balanceSats: bigint; pendingSats: bigint; utxos: number }>(
  groups: T[],
  column: GroupSort,
  ascending: boolean,
): T[] {
  const value = (v: T): string | number | bigint => {
    switch (column) {
      case 'name':
        return v.group.name;
      case 'required':
        return v.group.m;
      case 'total':
        return v.group.n;
      case 'utxos':
        return v.utxos;
      case 'txid':
        return v.group.txid;
      case 'balance':
        return v.balanceSats;
      case 'pending':
        return v.pendingSats;
    }
  };
  return [...groups].sort((a, b) => (ascending ? compare(value(a), value(b)) : compare(value(b), value(a))));
}

const createdMs = (tx: MultisigTransaction) => (tx.created ? timestampDate(tx.created).getTime() : 0);

/** The transactions in the order of one column. The drafts that need signatures are first. */
export function sortTransactions(txs: MultisigTransaction[], column: TransactionSort, ascending: boolean): MultisigTransaction[] {
  const first = (tx: MultisigTransaction) => needsSigning(tx.status) && tx.type !== TxType.DEPOSIT;
  const value = (tx: MultisigTransaction): number => {
    switch (column) {
      case 'date':
        return createdMs(tx);
      case 'status':
        return tx.status;
      case 'signatures':
        return signatureCount(tx);
      case 'type':
        return tx.type;
      case 'confirmations':
        return tx.confirmations;
      case 'amount':
        return tx.amount;
    }
  };
  return [...txs].sort(
    (a, b) => Number(first(b)) - Number(first(a)) || (ascending ? value(a) - value(b) : value(b) - value(a)),
  );
}

/** The status of a transaction as a row shows it. */
export const statusLabel: Record<TxStatus, string> = {
  [TxStatus.UNSPECIFIED]: 'Needs signatures',
  [TxStatus.NEEDS_SIGNATURES]: 'Needs signatures',
  [TxStatus.AWAITING_SIGNED_PSBTS]: 'Awaiting signed PSBTs',
  [TxStatus.READY_TO_COMBINE]: 'Ready to combine',
  [TxStatus.READY_FOR_BROADCAST]: 'Ready to broadcast',
  [TxStatus.BROADCASTED]: 'Broadcasted',
  [TxStatus.CONFIRMED]: 'Confirmed',
  [TxStatus.COMPLETED]: 'Completed',
  [TxStatus.VOIDED]: 'Voided',
};

/** "1 of 2 signatures". */
export const signaturesText = (tx: MultisigTransaction) => `${signatureCount(tx)} of ${tx.requiredSignatures} signatures`;

/** The second line of a transaction row, such as "1 of 2 signatures" or "Confirmed · 2 Dec". */
export function txStatusText(tx: MultisigTransaction): string {
  if (tx.type === TxType.DEPOSIT) {
    return `${typeName(tx.type)} · ${statusLabel[tx.status]}`;
  }
  if (tx.status === TxStatus.NEEDS_SIGNATURES || tx.status === TxStatus.AWAITING_SIGNED_PSBTS) {
    return signaturesText(tx);
  }
  if (tx.status === TxStatus.CONFIRMED || tx.status === TxStatus.COMPLETED) {
    const time = tx.broadcastTime ?? tx.created;
    return time ? `${statusLabel[tx.status]} · ${formatDay(timestampDate(time))}` : statusLabel[tx.status];
  }
  return statusLabel[tx.status];
}

/** True while a transaction is not confirmed and not voided. */
export const txWaits = (status: TxStatus) =>
  status !== TxStatus.CONFIRMED && status !== TxStatus.COMPLETED && status !== TxStatus.VOIDED;

/** "2 of 3 · 4 UTXOs". */
export function groupLine(m: number, n: number, utxos: number): string {
  return `${m} of ${n} · ${utxos} UTXO${utxos === 1 ? '' : 's'}`;
}

const outpoint = (txid: string, vout: number) => `${txid}:${vout}`;

/** The coins that the open drafts spend, by outpoint. */
export function heldInputs(txs: MultisigTransaction[]): MultisigHistoryInput[] {
  const held = new Map<string, MultisigHistoryInput>();
  for (const tx of txs.filter(isDraft)) {
    for (const input of tx.inputs) {
      held.set(outpoint(input.txid, input.vout), create(MultisigHistoryInputSchema, { txid: input.txid, vout: input.vout }));
    }
  }
  return [...held.values()];
}

export type SpendableCoins = { freeSats: bigint; freeCount: number; heldSats: bigint; held: MultisigHistoryInput[] };

/** Splits the safe coins into the coins that open drafts spend and the free coins. */
export function spendableCoins(coins: MultisigUtxo[], txs: MultisigTransaction[]): SpendableCoins {
  const held = heldInputs(txs);
  const heldSet = new Set(held.map((i) => outpoint(i.txid, i.vout)));
  let freeSats = 0n;
  let freeCount = 0;
  let heldSats = 0n;
  for (const coin of coins.filter((c) => c.safe)) {
    if (heldSet.has(outpoint(coin.txid, coin.vout))) {
      heldSats += coin.amountSats;
    } else {
      freeSats += coin.amountSats;
      freeCount++;
    }
  }
  return { freeSats, freeCount, heldSats, held };
}

export function loungeGroup(group: MultisigGroup): LoungeGroup {
  return create(LoungeGroupSchema, {
    m: group.m,
    n: group.n,
    keys: group.keys.map((k) => ({
      xpub: k.xpub,
      derivationPath: k.derivationPath,
      fingerprint: k.fingerprint,
      originPath: k.originPath,
      isWallet: k.isWallet,
    })),
  });
}

/** The full group message that the sign, combine, sync and publish calls take. */
export function groupData(group: MultisigGroup): GroupData {
  return create(GroupDataSchema, {
    id: group.id,
    name: group.name,
    n: group.n,
    m: group.m,
    keys: group.keys.map((k) => ({
      owner: k.owner,
      xpub: k.xpub,
      derivationPath: k.derivationPath,
      fingerprint: k.fingerprint,
      originPath: k.originPath,
      isWallet: k.isWallet,
    })),
    created: group.created,
    descriptorReceive: group.descriptorReceive,
    descriptorChange: group.descriptorChange,
    watchWalletName: group.watchWalletName,
    txid: group.txid,
  });
}

/** A stored group from a group that the lounge service decoded. walletKeys holds the indices of the wallet keys. */
export function groupFromData(data: GroupData, owned: number[]): MultisigGroup {
  return create(MultisigGroupSchema, {
    id: data.id,
    name: data.name,
    n: data.n,
    m: data.m,
    created: data.created,
    txid: data.txid,
    descriptorReceive: data.descriptorReceive,
    descriptorChange: data.descriptorChange,
    watchWalletName: data.watchWalletName,
    keys: data.keys.map((k, i) =>
      create(MultisigKeySchema, {
        owner: k.owner,
        xpub: k.xpub,
        derivationPath: k.derivationPath,
        fingerprint: k.fingerprint,
        originPath: k.originPath,
        isWallet: owned.includes(i),
      }),
    ),
  });
}

/** The group with isWallet set for the keys at the indices in owned. */
export function withWalletKeys(group: MultisigGroup, owned: number[]): MultisigGroup {
  if (group.keys.every((k, i) => k.isWallet === owned.includes(i))) {
    return group;
  }
  return create(MultisigGroupSchema, {
    ...group,
    keys: group.keys.map((k, i) => create(MultisigKeySchema, { ...k, isWallet: owned.includes(i) })),
  });
}

const historyStatus = (tx: MultisigHistoryTx) =>
  tx.status === 'confirmed' ? TxStatus.CONFIRMED : tx.status === 'conflicted' ? TxStatus.VOIDED : TxStatus.BROADCASTED;

const historyPayees = (tx: MultisigHistoryTx): TxPayee[] =>
  tx.payees.map((p) => create(TxPayeeSchema, { address: p.address, amountSats: p.amountSats }));

const signerXpubs = (group: MultisigGroup, tx: MultisigHistoryTx) => new Set(tx.signerKeyIndices.map((i) => group.keys[i].xpub));

/** The row id of a restored transaction. One transaction can pay many groups, and each group keeps its own row. */
export const historyRowId = (groupId: string, txid: string) => `${txid}:${groupId}`;

function historyToTransaction(group: MultisigGroup, tx: MultisigHistoryTx, fee: number): MultisigTransaction {
  const time = timestampFromDate(new Date(Number(tx.time) * 1000));
  const signers = signerXpubs(group, tx);
  return create(MultisigTransactionSchema, {
    id: historyRowId(group.id, tx.txid),
    groupId: group.id,
    keyPsbts: group.keys.map((k) =>
      create(KeyPSBTStatusSchema, {
        keyId: k.xpub,
        isSigned: signers.has(k.xpub),
        signedAt: signers.has(k.xpub) ? time : undefined,
      }),
    ),
    inputs: tx.inputs.map((i) => create(UtxoDetailSchema, { txid: i.txid, vout: i.vout, confirmations: tx.confirmations })),
    destination: tx.destination,
    amount: btc(tx.amountSats),
    status: historyStatus(tx),
    type: tx.isDeposit ? TxType.DEPOSIT : TxType.WITHDRAWAL,
    created: time,
    fee,
    confirmations: tx.confirmations,
    broadcastTime: time,
    finalHex: tx.finalHex,
    txid: tx.txid,
    payees: historyPayees(tx),
    requiredSignatures: group.m,
  });
}

function adoptHistory(group: MultisigGroup, draft: MultisigTransaction, tx: MultisigHistoryTx, fee: number) {
  const time = timestampFromDate(new Date(Number(tx.time) * 1000));
  const signers = signerXpubs(group, tx);
  return create(MultisigTransactionSchema, {
    ...draft,
    txid: tx.txid,
    status: historyStatus(tx),
    confirmations: tx.confirmations,
    fee,
    finalHex: tx.finalHex,
    broadcastTime: time,
    payees: historyPayees(tx),
    keyPsbts: draft.keyPsbts.map((k) =>
      create(KeyPSBTStatusSchema, {
        keyId: k.keyId,
        psbt: k.isSigned ? k.psbt : '',
        isSigned: signers.has(k.keyId),
        signedAt: signers.has(k.keyId) ? (k.signedAt ?? time) : undefined,
      }),
    ),
  });
}

function draftOf(drafts: MultisigTransaction[], tx: MultisigHistoryTx): MultisigTransaction | undefined {
  if (tx.status === 'conflicted' || tx.isDeposit || tx.inputs.length === 0) {
    return undefined;
  }
  const spent = new Set(tx.inputs.map((i) => outpoint(i.txid, i.vout)));
  return drafts.find(
    (d) =>
      d.destination === tx.destination &&
      sats(d.amount) === tx.amountSats &&
      d.inputs.length === spent.size &&
      d.inputs.every((i) => spent.has(outpoint(i.txid, i.vout))),
  );
}

const samePayees = (a: TxPayee[], b: TxPayee[]) =>
  a.length === b.length && a.every((p, i) => p.address === b[i].address && p.amountSats === b[i].amountSats);

/** The rows of a group after the chain history: the rows that changed, by id. */
export function mergeHistory(group: MultisigGroup, rows: MultisigTransaction[], history: MultisigHistoryTx[]) {
  const byTxid = new Map(rows.filter((r) => r.txid !== '').map((r) => [r.txid, r]));
  const drafts = rows.filter((r) => r.txid === '' && r.status !== TxStatus.VOIDED);
  const changed: MultisigTransaction[] = [];
  for (const tx of history) {
    const existing = byTxid.get(tx.txid);
    const fee = tx.feeSats !== undefined ? btc(tx.feeSats) : undefined;
    if (!existing) {
      const draft = draftOf(drafts, tx);
      if (!draft) {
        changed.push(historyToTransaction(group, tx, fee ?? 0));
        continue;
      }
      drafts.splice(drafts.indexOf(draft), 1);
      changed.push(adoptHistory(group, draft, tx, fee ?? draft.fee));
      continue;
    }
    const status = historyStatus(tx);
    const restoredFee = fee ?? existing.fee;
    const payees = historyPayees(tx);
    if (
      existing.status !== status ||
      existing.confirmations !== tx.confirmations ||
      existing.fee !== restoredFee ||
      !samePayees(existing.payees, payees)
    ) {
      changed.push(
        create(MultisigTransactionSchema, { ...existing, status, confirmations: tx.confirmations, fee: restoredFee, payees }),
      );
    }
  }
  const spentCoins = new Set(
    history.filter((tx) => tx.status !== 'conflicted').flatMap((tx) => tx.inputs.map((i) => outpoint(i.txid, i.vout))),
  );
  for (const draft of drafts) {
    if (draft.inputs.some((i) => spentCoins.has(outpoint(i.txid, i.vout)))) {
      changed.push(create(MultisigTransactionSchema, { ...draft, status: TxStatus.VOIDED }));
    }
  }
  return changed;
}

/** The rows with the changed rows in place of the stored ones. */
export function applyChanges(rows: MultisigTransaction[], changed: MultisigTransaction[]): MultisigTransaction[] {
  const byId = new Map(changed.map((t) => [t.id, t]));
  const kept = rows.map((r) => byId.get(r.id) ?? r);
  const known = new Set(rows.map((r) => r.id));
  return [...kept, ...changed.filter((t) => !known.has(t.id))];
}

/** The key slots after a PSBT: a key that signed every input holds it as signed, an empty slot gets it to sign. */
export function recordSlots(
  tx: MultisigTransaction,
  group: MultisigGroup,
  psbt: string,
  signers: Set<string>,
  now: Date,
): { slots: KeyPSBTStatus[]; newlySigned: Set<string> } {
  const old = new Map(tx.keyPsbts.map((s) => [s.keyId, s]));
  const newlySigned = new Set<string>();
  const slots = group.keys.map((key) => {
    const slot = old.get(key.xpub);
    if (slot?.isSigned) {
      return slot;
    }
    if (signers.has(key.xpub)) {
      newlySigned.add(key.xpub);
      return create(KeyPSBTStatusSchema, { keyId: key.xpub, psbt, isSigned: true, signedAt: timestampFromDate(now) });
    }
    if (slot && slot.psbt !== '') {
      return slot;
    }
    return create(KeyPSBTStatusSchema, { keyId: key.xpub, psbt, isSigned: false });
  });
  return { slots, newlySigned };
}

/** The group with the PSBTs of a transaction stored on the wallet keys that signed it, or null for no change. */
export function storePsbtInGroup(
  group: MultisigGroup,
  txId: string,
  signed: Set<string>,
  initialPsbt: string,
  signedPsbt: string,
): MultisigGroup | null {
  if (!group.transactionIds.includes(txId)) {
    return null;
  }
  let changed = false;
  const keys = group.keys.map((k) => {
    if (!k.isWallet || !signed.has(k.xpub)) {
      return k;
    }
    changed = true;
    return create(MultisigKeySchema, {
      ...k,
      activePsbts: { ...k.activePsbts, [txId]: signedPsbt },
      initialPsbts: { ...k.initialPsbts, [txId]: initialPsbt },
    });
  });
  return changed ? create(MultisigGroupSchema, { ...group, keys }) : null;
}

/** The group without the PSBTs of a transaction, or null for no change. */
export function cleanupPsbtFromGroup(group: MultisigGroup, txId: string): MultisigGroup | null {
  if (!group.transactionIds.includes(txId)) {
    return null;
  }
  let changed = false;
  const keys = group.keys.map((k: MultisigKey) => {
    if (!k.isWallet || !(txId in k.activePsbts || txId in k.initialPsbts)) {
      return k;
    }
    changed = true;
    const activePsbts = { ...k.activePsbts };
    const initialPsbts = { ...k.initialPsbts };
    delete activePsbts[txId];
    delete initialPsbts[txId];
    return create(MultisigKeySchema, { ...k, activePsbts, initialPsbts });
  });
  return changed ? create(MultisigGroupSchema, { ...group, keys }) : null;
}

/** The group id: the first 3 bytes of the double SHA-256 of the xpubs in xpub order. */
export function groupIdFor(xpubs: string[]): string {
  const joined = [...xpubs].sort().join('');
  return toHex(sha256(sha256(new TextEncoder().encode(joined))).slice(0, 3));
}

/** The draft id: the first 4 bytes of the double SHA-256 of the PSBT and the destination, upper case. */
export function transactionIdFor(psbt: string, destination: string): string {
  return toHex(sha256(sha256(new TextEncoder().encode(psbt + destination))).slice(0, 4)).toUpperCase();
}

/** The first problem with the group size, or null. */
export function parameterError(mText: string, nText: string): string | null {
  const m = /^\d+$/.test(mText.trim()) ? Number(mText) : Number.NaN;
  const n = /^\d+$/.test(nText.trim()) ? Number(nText) : Number.NaN;
  if (Number.isNaN(m) || Number.isNaN(n)) {
    return 'Please enter valid numbers';
  }
  if (m > n) {
    return 'Required signatures (m) must be less than or equal to total keys (n)';
  }
  if (m < 1) {
    return 'Required signatures must be at least 1';
  }
  if (m > 15) {
    return 'Required signatures cannot exceed 15';
  }
  if (n > 15) {
    return 'Total keys cannot exceed 15';
  }
  return null;
}

const base58 = /^[1-9A-HJ-NP-Za-km-z]+$/;

export function isValidXpub(xpub: string, network: string): boolean {
  const prefix = usesMainnetParams(network) ? 'xpub' : 'tpub';
  return xpub.startsWith(prefix) && xpub.length >= 100 && xpub.length <= 120 && base58.test(xpub);
}

export const xpubPrefix = (network: string) => (usesMainnetParams(network) ? 'xpub' : 'tpub');

/** True for a path that the wallet makes for multisig keys: m/84'/coin'/index' with an index from 8000. */
export function isWalletGeneratedPath(path: string): boolean {
  const match = /m\/84'\/[01]'\/(\d+)'/.exec(path);
  return match !== null && Number(match[1]) >= 8000;
}

export function uniqueKeyName(taken: string[], base = 'MyKey'): string {
  let i = 0;
  while (taken.includes(`${base}${i}`)) {
    i++;
  }
  return `${base}${i}`;
}

export type KeyFile = { owner: string; xpub: string; path: string; fingerprint: string; originPath: string | null };

const text = (v: unknown) => (typeof v === 'string' ? v : null);

/** The key of a .json or .conf key file. */
export function parseKeyFile(content: string): KeyFile {
  let data: Record<string, unknown>;
  try {
    data = JSON.parse(content);
  } catch {
    throw new Error('Invalid conf file format: File must be valid JSON');
  }
  if (data.xpub == null && data.extended_public_key == null && data.pubkey == null) {
    throw new Error('Key file missing required field: must contain xpub, extended_public_key, or pubkey');
  }
  return {
    owner: text(data.owner) ?? text(data.name) ?? '',
    xpub: text(data.xpub) ?? text(data.extended_public_key) ?? text(data.pubkey) ?? '',
    path: text(data.path) ?? text(data.derivation_path) ?? text(data.bip32_path) ?? '',
    fingerprint: text(data.fingerprint) ?? text(data.master_fingerprint) ?? '',
    originPath: text(data.origin_path) ?? text(data.origin),
  };
}

/** The JSON of a key file that Get Key saves. */
export function keyFileJson(key: { owner: string; xpub: string; path: string; fingerprint: string; originPath: string }) {
  return JSON.stringify(
    {
      owner: key.owner,
      xpub: key.xpub,
      path: key.path,
      fingerprint: key.fingerprint,
      origin_path: key.originPath,
      is_wallet: true,
    },
    null,
    2,
  );
}

/** The file name and JSON of a PSBT export. */
export function psbtExport(
  tx: MultisigTransaction,
  psbt: string,
  keyOwner: string,
  isSigned: boolean,
  isInitial: boolean,
  now: Date,
): { name: string; json: string } {
  const data = {
    transaction_id: tx.id,
    psbt,
    is_signed: isSigned,
    key_owner: keyOwner,
    ...(isInitial ? { is_initial: true } : {}),
    exported_at: now.toISOString(),
  };
  return {
    name: `psbt_${isSigned ? 'signed' : 'unsigned'}_${tx.id.slice(0, 4)}_${now.getTime()}_${keyOwner}.json`,
    json: JSON.stringify(data, null, 2),
  };
}

export type PsbtImport = {
  transactionId: string;
  psbt: string;
  isSigned: boolean;
  keyOwner: string | null;
  exportedAt: string | null;
};

/** The PSBT of an export file. */
export function parsePsbtExport(content: string): PsbtImport {
  let data: Record<string, unknown>;
  try {
    data = JSON.parse(content);
    if (!('transaction_id' in data) || !('psbt' in data)) {
      throw new Error('Invalid PSBT export format');
    }
  } catch (err) {
    throw new Error(`Invalid JSON format: ${err instanceof Error ? err.message : String(err)}`);
  }
  return {
    transactionId: text(data.transaction_id) ?? '',
    psbt: text(data.psbt) ?? '',
    isSigned: data.is_signed === true,
    keyOwner: text(data.key_owner),
    exportedAt: text(data.exported_at),
  };
}

function base64Bytes(value: string): Uint8Array {
  return Uint8Array.from(atob(value), (c) => c.charCodeAt(0));
}

/** A group from an indexed OP_RETURN message, as BitDrive writes it. It throws the Flutter error text. */
export function decodeIndexedGroup(message: string, txid: string): MultisigGroup {
  if (!message.includes('|')) {
    throw new Error('Invalid OP_RETURN format - not a BitDrive transaction');
  }
  const parts = message.split('|');
  if (parts.length !== 2) {
    throw new Error('Invalid OP_RETURN format');
  }
  const metadata = base64Bytes(parts[0]);
  if (metadata.length !== 9) {
    throw new Error('Invalid metadata format');
  }
  const flags = metadata[0];
  if ((flags & 0x02) === 0) {
    throw new Error('Transaction is not marked as multisig');
  }
  if ((flags & 0x01) !== 0) {
    throw new Error('Cannot import encrypted multisig data - encryption key required');
  }
  const json = JSON.parse(new TextDecoder().decode(base64Bytes(parts[1]))) as Record<string, unknown>;
  const keys = (Array.isArray(json.keys) ? json.keys : []) as Record<string, unknown>[];
  const id = text(json.id) ?? '';
  return create(MultisigGroupSchema, {
    id,
    name: text(json.name) ?? '',
    n: Number(json.n ?? 0),
    m: Number(json.m ?? 0),
    created: BigInt(Number(json.created ?? 0)),
    txid,
    baseDescriptor: text(json.descriptor) ?? '',
    descriptorReceive: text(json.descriptorReceive) ?? text(json.descriptor_receive) ?? '',
    descriptorChange: text(json.descriptorChange) ?? text(json.descriptor_change) ?? '',
    watchWalletName: text(json.watch_wallet_name) ?? `multisig_${id}`,
    keys: keys.map((k) =>
      create(MultisigKeySchema, {
        owner: text(k.owner) ?? '',
        xpub: text(k.xpub) ?? text(k.pubkey) ?? '',
        derivationPath: text(k.path) ?? '',
        fingerprint: text(k.fingerprint) ?? '',
        originPath: text(k.origin_path) ?? '',
        isWallet: k.is_wallet === true,
      }),
    ),
  });
}

export function middleEllipsis(value: string, keep = 20): string {
  return value.length <= keep * 2 + 1 ? value : `${value.slice(0, keep)}…${value.slice(-keep)}`;
}

/** The detail lines that name where a transaction pays: one Pays line per payee of a spend to many addresses. */
export function recipientLines(tx: MultisigTransaction, coin: (sats: bigint) => string): [string, string][] {
  if (tx.payees.length < 2) {
    return [['Destination:', tx.destination]];
  }
  return tx.payees.map((p) => [`Pays ${middleEllipsis(p.address, 8)}`, coin(p.amountSats)]);
}

/** The owner name of a key slot. */
export function keyOwner(group: MultisigGroup, keyId: string): string {
  return group.keys.find((k) => k.xpub === keyId)?.owner ?? 'Unknown';
}

/** What a key did with the transaction, and the tone of its status dot. */
export function keyStatus(tx: MultisigTransaction, key: MultisigKey): { label: string; tone: Tone } {
  const slot = tx.keyPsbts.find((kp) => kp.keyId === key.xpub);
  if (slot?.isSigned) {
    return { label: 'Signed', tone: 'success' };
  }
  if (!slot || slot.psbt === '') {
    return { label: 'No PSBT available', tone: 'neutral' };
  }
  if (key.isWallet) {
    return { label: 'Ready to sign', tone: 'warning' };
  }
  return { label: 'Awaiting external signature', tone: 'neutral' };
}

/** The output addresses of a decoded PSBT and the change outputs of the group, from decodepsbt. */
export type DecodedPsbt = {
  tx: { vin?: { txid?: string; vout?: number }[]; vout: { value: number; scriptPubKey?: { address?: string } }[] };
  outputs: { bip32_derivs?: { path: string }[] }[];
  fee?: number;
};

/** The change indexes that the bip32 paths of a PSBT output name. */
export function changeIndexes(output: { bip32_derivs?: { path: string }[] }): number[] {
  const found = new Set<number>();
  for (const d of output.bip32_derivs ?? []) {
    const match = /\/1\/(\d+)$/.exec(d.path);
    if (match) {
      found.add(Number(match[1]));
    }
  }
  return [...found];
}
