'use client';

import { create } from '@bufbuild/protobuf';
import { Code, ConnectError } from '@connectrpc/connect';
import { useQuery } from '@tanstack/react-query';
import {
  type MultisigGroup,
  MultisigService,
  type MultisigTransaction,
  MultisigTransactionSchema,
  type TxStatus,
} from '@/gen/multisig/v1/multisig_pb';
import { MultisigLoungeService, type MultisigUtxo } from '@/gen/multisiglounge/v1/multisiglounge_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import {
  applyChanges,
  cleanupPsbtFromGroup,
  draftStatus,
  groupData,
  isDraft,
  loungeGroup,
  mergeHistory,
  recordSlots,
  statusName,
  storePsbtInGroup,
  withStatus,
  withWalletKeys,
} from '@/lib/multisig';
import { keys, useWallets } from '@/lib/queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';

export type CallOptions = { headers?: Record<string, string> };

export type GroupView = {
  group: MultisigGroup;
  balanceSats: bigint;
  pendingSats: bigint;
  utxos: number;
  coins: MultisigUtxo[];
};

export type MultisigState = {
  groups: GroupView[];
  transactions: MultisigTransaction[];
  /** The groups whose watch-only wallet does not exist, with the reason. */
  missing: string[];
};

export const multisigKey = (walletId: string) => [...keys.l1, 'multisig', walletId];

export function useMultisigClients() {
  return {
    store: useBitwindowdClient(MultisigService),
    lounge: useClient(MultisigLoungeService),
    orchestrator: useClient(OrchestratorService),
  };
}

export type MultisigClients = ReturnType<typeof useMultisigClients>;

/** Groups, balances and transactions. The chain history of each group merges into the stored rows, and nothing is saved. */
export function useMultisig() {
  const clients = useMultisigClients();
  const wallets = useWallets();
  const walletId = wallets.data?.activeWalletId ?? '';
  return useQuery({
    queryKey: multisigKey(walletId),
    enabled: wallets.isSuccess,
    queryFn: () => readMultisig(clients, walletId),
  });
}

export async function readMultisig({ store, lounge }: MultisigClients, walletId: string): Promise<MultisigState> {
  const [listed, stored] = await Promise.all([store.listGroups({}), store.listTransactions({ groupId: '' })]);
  const missing: string[] = [];
  let transactions = stored.transactions;
  const groups = await Promise.all(
    listed.groups.map(async (saved): Promise<GroupView> => {
      if (!walletId) {
        return { group: withWalletKeys(saved, []), balanceSats: 0n, pendingSats: 0n, utxos: 0, coins: [] };
      }
      const owned = await lounge.findWalletKeys({ group: groupData(saved), walletId });
      const group = withWalletKeys(saved, owned.walletKeyIndices);
      try {
        const [balance, history] = await Promise.all([
          lounge.getGroupBalance({ group: groupData(group), walletId }),
          lounge.getGroupHistory({ group: groupData(group), walletId }),
        ]);
        const rows = transactions.filter((t) => t.groupId === group.id);
        transactions = applyChanges(transactions, mergeHistory(group, rows, history.transactions));
        return {
          group,
          balanceSats: balance.confirmedSats,
          pendingSats: balance.pendingSats,
          utxos: balance.utxoCount,
          coins: balance.utxos.filter((u) => u.safe),
        };
      } catch (err) {
        const e = ConnectError.from(err);
        if (e.code !== Code.NotFound) {
          throw err;
        }
        missing.push(`${group.name}: ${e.rawMessage}`);
        return { group, balanceSats: 0n, pendingSats: 0n, utxos: 0, coins: [] };
      }
    }),
  );
  return { groups, transactions, missing };
}

/** The stored transaction, or null when bitwindowd has none with that id. */
export async function storedTransaction({ store }: MultisigClients, id: string): Promise<MultisigTransaction | null> {
  try {
    return await store.getTransaction({ transactionId: id });
  } catch (err) {
    if (ConnectError.from(err).code === Code.NotFound) {
      return null;
    }
    throw err;
  }
}

/** The xpubs of the group keys whose signature is on every input of the PSBT. */
export async function signedKeys({ lounge }: MultisigClients, psbt: string, group: MultisigGroup): Promise<Set<string>> {
  const res = await lounge.validatePsbt({ psbtBase64: psbt, requiredSigs: group.m, group: loungeGroup(group) });
  if (res.error) {
    throw new Error(`invalid PSBT: ${res.error}`);
  }
  return new Set(res.signedXpubs);
}

/** Records a PSBT on a draft and stores it on the wallet keys that signed it. Returns the xpubs that signed it. */
export async function recordPsbt(
  clients: MultisigClients,
  transactionId: string,
  psbt: string,
  groups: MultisigGroup[],
  options: CallOptions,
): Promise<Set<string>> {
  const tx = await storedTransaction(clients, transactionId);
  if (!tx) {
    throw new Error(`Transaction not found: ${transactionId}`);
  }
  if (!isDraft(tx)) {
    throw new Error(`Transaction ${transactionId} is ${statusName[tx.status].toLowerCase()}`);
  }
  const group = groups.find((g) => g.id === tx.groupId);
  if (!group) {
    throw new Error(`Group not found: ${tx.groupId}`);
  }
  const [draft, incoming] = await Promise.all(
    [tx.initialPsbt, psbt].map((p) => coreCall<{ tx: { txid: string } }>(clients, 'decodepsbt', [p], options)),
  );
  if (draft.tx.txid !== incoming.tx.txid) {
    throw new Error(`The PSBT spends another transaction than ${transactionId}`);
  }
  const signers = await signedKeys(clients, psbt, group);
  const { slots, newlySigned } = recordSlots(tx, group, psbt, signers, new Date());
  const recorded = create(MultisigTransactionSchema, { ...tx, keyPsbts: slots });
  await clients.store.saveTransaction(
    { transaction: create(MultisigTransactionSchema, { ...recorded, status: draftStatus(recorded, group) }) },
    options,
  );
  const updated = storePsbtInGroup(group, transactionId, newlySigned, tx.initialPsbt, psbt);
  if (updated) {
    await clients.store.saveGroup({ group: updated }, options);
  }
  return signers;
}

/** Sets a stored transaction to a new status. */
export async function updateStatus(
  clients: MultisigClients,
  transactionId: string,
  status: TxStatus,
  options: CallOptions,
  change: { txid?: string; broadcastTime?: Date } = {},
): Promise<void> {
  const tx = await storedTransaction(clients, transactionId);
  if (!tx) {
    throw new Error(`Transaction not found: ${transactionId}`);
  }
  await clients.store.saveTransaction({ transaction: withStatus(tx, status, change) }, options);
}

/** Removes the PSBTs of a transaction from the wallet keys of its group. */
export async function cleanupPsbt(
  clients: MultisigClients,
  transactionId: string,
  groups: MultisigGroup[],
  options: CallOptions,
): Promise<void> {
  for (const group of groups) {
    const updated = cleanupPsbtFromGroup(group, transactionId);
    if (updated) {
      await clients.store.saveGroup({ group: updated }, options);
    }
  }
}

/** Calls bitcoind through drivechaind and decodes the JSON result. */
export async function coreCall<T>(
  { orchestrator }: MultisigClients,
  method: string,
  params: unknown[],
  options: CallOptions,
  wallet = '',
): Promise<T> {
  const res = await orchestrator.coreRawCall({ method, paramsJson: JSON.stringify(params), wallet }, options);
  return JSON.parse(res.resultJson) as T;
}
