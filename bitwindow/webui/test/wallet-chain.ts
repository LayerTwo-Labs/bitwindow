import { create } from '@bufbuild/protobuf';
import { Transaction } from 'bitcoinjs-lib';
import {
  type AddressTransaction,
  AddressTransactionSchema,
  type AddressUtxo,
  AddressUtxoSchema,
  FeeEstimateSchema,
  type ThunderUtxo,
  ThunderUtxoSchema,
} from '@/gen/orchestrator/v1/address_pb';
import type { AddressSource } from '@/lib/wallet/source';

export const testMnemonic =
  'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

/** An in-memory chain behind the AddressSource calls, funded with real raw transactions. */
export class FakeChain implements AddressSource {
  readonly txs: AddressTransaction[] = [];
  readonly utxos: AddressUtxo[] = [];
  readonly raw = new Map<string, string>();
  readonly broadcasts: string[] = [];
  readonly listCalls: string[][] = [];
  feeRate = 2;
  readonly thunderUtxos: ThunderUtxo[] = [];
  readonly thunderSubmits: string[] = [];
  readonly thunderCalls: string[][] = [];
  thunderTxid: (transactionJson: string) => string = () => '';

  /** Adds a Thunder coin of valueSats at address, as get_utxos gives it. */
  fundThunder(address: string, valueSats: bigint, txidByte = this.thunderUtxos.length + 1): ThunderUtxo {
    const txid = txidByte.toString(16).padStart(2, '0').repeat(32);
    const utxo = create(ThunderUtxoSchema, {
      json: JSON.stringify({
        outpoint: { Regular: { txid, vout: 0 } },
        output: { address, content: { Value: Number(valueSats) } },
      }),
      outpointKind: 'Regular',
      txid,
      vout: 0,
      valueSats,
      address,
    });
    this.thunderUtxos.push(utxo);
    return utxo;
  }

  async listThunderUtxos(addresses: string[]): Promise<ThunderUtxo[]> {
    this.thunderCalls.push(addresses);
    return this.thunderUtxos.filter((u) => addresses.includes(u.address));
  }

  async submitThunderTransaction(transactionJson: string): Promise<string> {
    this.thunderSubmits.push(transactionJson);
    return this.thunderTxid(transactionJson);
  }

  /** Pays valueSats to script at address in a new transaction. */
  fund(address: string, script: Uint8Array, valueSats: bigint, blockHeight = 100): AddressUtxo {
    const tx = new Transaction();
    tx.version = 2;
    tx.addInput(new Uint8Array(32).fill(this.raw.size + 1), 0);
    tx.addOutput(script, valueSats);
    const txid = tx.getId();
    this.raw.set(txid, tx.toHex());
    this.txs.push(
      create(AddressTransactionSchema, {
        txid,
        blockHeight,
        blockTime: blockHeight > 0 ? 1_700_000_000n + BigInt(blockHeight) : 0n,
        feeSats: 200n,
        amounts: [{ address, receivedSats: valueSats, sentSats: 0n }],
      }),
    );
    const utxo = create(AddressUtxoSchema, {
      txid,
      vout: 0,
      valueSats,
      address,
      scriptPubkeyHex: Buffer.from(script).toString('hex'),
      blockHeight,
    });
    this.utxos.push(utxo);
    return utxo;
  }

  async listUtxos(addresses: string[]): Promise<AddressUtxo[]> {
    return this.utxos.filter((u) => addresses.includes(u.address));
  }

  async listTransactions(addresses: string[]): Promise<AddressTransaction[]> {
    this.listCalls.push(addresses);
    return this.txs
      .map((tx) => ({ ...tx, amounts: tx.amounts.filter((a) => addresses.includes(a.address)) }))
      .filter((tx) => tx.amounts.length > 0);
  }

  async feeEstimates(targetBlocks: number[]) {
    return targetBlocks.map((targetBlocks) => create(FeeEstimateSchema, { targetBlocks, satPerVbyte: this.feeRate }));
  }

  async broadcast(txHex: string): Promise<string> {
    this.broadcasts.push(txHex);
    return Transaction.fromHex(txHex).getId();
  }

  async transactionHex(txid: string): Promise<string> {
    const hex = this.raw.get(txid);
    if (!hex) {
      throw new Error(`unknown tx ${txid}`);
    }
    return hex;
  }
}
