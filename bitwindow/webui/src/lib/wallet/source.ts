import { createClient, type Transport } from '@connectrpc/connect';
import { DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import {
  AddressService,
  type AddressTransaction,
  type AddressUtxo,
  type FeeEstimate,
  type ThunderUtxo,
} from '@/gen/orchestrator/v1/address_pb';

/** The most addresses one AddressService call takes. */
export const maxAddressesPerCall = 200;

/** The Thunder calls of the orchestrator AddressService. */
export interface ThunderSource {
  listThunderUtxos(addresses: string[]): Promise<ThunderUtxo[]>;
  /** Returns the txid. */
  submitThunderTransaction(transactionJson: string): Promise<string>;
}

/** The address calls of the orchestrator AddressService that the browser wallet makes. */
export interface AddressSource extends ThunderSource {
  listUtxos(addresses: string[]): Promise<AddressUtxo[]>;
  listTransactions(addresses: string[]): Promise<AddressTransaction[]>;
  feeEstimates(targetBlocks: number[]): Promise<FeeEstimate[]>;
  broadcast(txHex: string): Promise<string>;
  transactionHex(txid: string): Promise<string>;
}

function batches<T>(items: T[], size: number): T[][] {
  const out: T[][] = [];
  for (let i = 0; i < items.length; i += size) {
    out.push(items.slice(i, i + size));
  }
  return out;
}

/** An AddressSource over a transport to the orchestrator. It splits long address lists into calls of 200. */
export function addressSource(transport: Transport): AddressSource {
  const client = createClient(AddressService, transport);
  return {
    listUtxos: async (addresses) =>
      (
        await Promise.all(
          batches(addresses, maxAddressesPerCall).map(async (part) => (await client.listUtxos({ addresses: part })).utxos),
        )
      ).flat(),
    listTransactions: async (addresses) => {
      const parts = await Promise.all(
        batches(addresses, maxAddressesPerCall).map(
          async (part) => (await client.listTransactions({ addresses: part })).transactions,
        ),
      );
      const byTxid = new Map<string, AddressTransaction>();
      for (const tx of parts.flat()) {
        const known = byTxid.get(tx.txid);
        if (known) {
          known.amounts.push(...tx.amounts);
        } else {
          byTxid.set(tx.txid, { ...tx, amounts: [...tx.amounts] });
        }
      }
      return [...byTxid.values()];
    },
    feeEstimates: async (targetBlocks) => (await client.getFeeEstimates({ targetBlocks })).estimates,
    broadcast: async (txHex) => (await client.broadcastTransaction({ txHex })).txid,
    transactionHex: async (txid) => (await client.getTransactionHex({ txid })).txHex,
    listThunderUtxos: async (addresses) =>
      (
        await Promise.all(
          batches(addresses, maxAddressesPerCall).map(
            async (part) => (await client.listThunderUtxos({ addresses: part })).utxos,
          ),
        )
      ).flat(),
    submitThunderTransaction: async (transactionJson) =>
      (await client.submitThunderTransaction({ transactionJson })).txid,
  };
}

/** The slots that hold an active sidechain, from bitwindowd. */
export function activeSlots(bitwindowd: Transport): () => Promise<number[]> {
  const client = createClient(DrivechainService, bitwindowd);
  return async () => (await client.listSidechains({})).sidechains.map((s) => s.slot);
}
