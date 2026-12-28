import {
  buildAndSignTransfer,
  buildAndSignWithdrawal,
  deriveKeys,
  loadThunderWasm,
  parseAddress,
  type ThunderInput,
  type ThunderSignedTransaction,
  type ThunderUtxo,
} from '@/lib/thunder-wasm';
import { sideFeeSats } from '@/lib/sidechains';
import type { ThunderSource } from '@/lib/wallet/source';
import { InsufficientFunds, type SendPreview, type WalletBalance, type WalletTx } from '@/lib/wallet/types';

/** The first key index of the Thunder node wallet. Change goes back to it, so no spend moves coins out of the scan. */
export const firstThunderIndex = 1;

export const thunderGapLimit = 20;

/** A Thunder coin with the key index of its address. */
export type ThunderCoin = { utxo: ThunderUtxo; keyIndex: number; id: string; txid: string; valueSats: bigint };

/** A submitted Thunder transaction that the UTXO set does not show yet. */
export type PendingThunderTx = {
  txid: string;
  /** The ids of the coins it spends; see coinId. */
  inputs: string[];
  spentSats: bigint;
  changeSats: bigint;
};

/** Keeps the pending Thunder transactions of the wallet. */
export interface PendingThunderStore {
  list(): Promise<PendingThunderTx[]>;
  put(tx: PendingThunderTx): Promise<void>;
  delete(txid: string): Promise<void>;
}

/** A PendingThunderStore in memory. */
export function memoryPendingStore(): PendingThunderStore {
  const txs = new Map<string, PendingThunderTx>();
  return {
    list: async () => [...txs.values()],
    put: async (tx) => {
      txs.set(tx.txid, tx);
    },
    delete: async (txid) => {
      txs.delete(txid);
    },
  };
}

/** The id of a coin of the Thunder UTXO set. */
export function coinId(u: { outpointKind: string; txid: string; vout: number }): string {
  return `${u.outpointKind}:${u.txid}:${u.vout}`;
}

export type ThunderScan = {
  /** The coins the wallet can spend: no pending transaction spends them, and none is an immature deposit. */
  coins: ThunderCoin[];
  pending: PendingThunderTx[];
  immatureSats: bigint;
  nextIndex: number;
};

/** The Thunder keys of a BIP39 seed, signed in the browser through the Thunder signer. */
export class ThunderAccount {
  private readonly addresses = new Map<number, string>();
  private readonly indexes = new Map<string, number>();

  constructor(private readonly seed: Uint8Array) {}

  address(index: number): string {
    const known = this.addresses.get(index);
    if (known) {
      return known;
    }
    const { address } = deriveKeys(this.seed, index);
    this.addresses.set(index, address);
    this.indexes.set(address, index);
    return address;
  }

  indexOf(address: string): number | undefined {
    return this.indexes.get(address);
  }

  transfer(inputs: ThunderInput[], to: string, amountSats: bigint, changeAddress: string): ThunderSignedTransaction {
    return buildAndSignTransfer(this.seed, {
      inputs,
      recipients: [{ address: to, valueSats: amountSats }],
      feeSats: sideFeeSats,
      changeAddress,
    });
  }

  withdraw(
    inputs: ThunderInput[],
    request: { mainchainAddress: string; amountSats: bigint; feeSats: bigint; mainchainFeeSats: bigint },
    changeAddress: string,
  ): ThunderSignedTransaction {
    return buildAndSignWithdrawal(this.seed, { inputs, ...request, changeAddress });
  }

  wipe(): void {
    this.seed.fill(0);
    this.addresses.clear();
    this.indexes.clear();
  }
}

type Picked = { inputs: ThunderInput[]; ids: string[]; totalSats: bigint; change: bigint };

/** The Thunder half of the browser wallet. Its chain data comes from the AddressService Thunder calls. */
export class ThunderChain {
  private scanning: Promise<ThunderScan> | null = null;

  constructor(
    private readonly account: () => ThunderAccount,
    private readonly source: ThunderSource,
    private readonly pendingStore: PendingThunderStore,
  ) {}

  /**
   * Scans from index 1 until thunderGapLimit addresses in a row hold no coin. A pending transaction
   * whose inputs left the UTXO set is confirmed, so the scan drops it.
   */
  scan(): Promise<ThunderScan> {
    if (!this.scanning) {
      this.scanning = this.runScan().finally(() => {
        this.scanning = null;
      });
    }
    return this.scanning;
  }

  private async runScan(): Promise<ThunderScan> {
    await loadThunderWasm();
    const account = this.account();
    const all: ThunderCoin[] = [];
    let immatureSats = 0n;
    let nextIndex = firstThunderIndex;
    for (let start = firstThunderIndex; start - nextIndex < thunderGapLimit; start += thunderGapLimit) {
      const batch = Array.from({ length: thunderGapLimit }, (_, i) => account.address(start + i));
      for (const u of await this.source.listThunderUtxos(batch)) {
        const keyIndex = account.indexOf(u.address);
        if (keyIndex === undefined) {
          throw new Error(`the server gave a Thunder coin at ${u.address}, which is not a wallet address`);
        }
        nextIndex = Math.max(nextIndex, keyIndex + 1);
        const utxo = JSON.parse(u.json) as ThunderUtxo;
        if (!('Value' in utxo.output.content)) {
          continue;
        }
        if (u.immature) {
          immatureSats += u.valueSats;
        } else {
          all.push({ utxo, keyIndex, id: coinId(u), txid: u.txid, valueSats: u.valueSats });
        }
      }
    }
    const held = new Set(all.map((c) => c.id));
    const pending: PendingThunderTx[] = [];
    for (const tx of await this.pendingStore.list()) {
      if (tx.inputs.some((id) => held.has(id))) {
        pending.push(tx);
      } else {
        await this.pendingStore.delete(tx.txid);
      }
    }
    const spent = new Set(pending.flatMap((tx) => tx.inputs));
    return { coins: all.filter((c) => !spent.has(c.id)), pending, immatureSats, nextIndex };
  }

  async balance(): Promise<WalletBalance> {
    const { coins, pending, immatureSats } = await this.scan();
    return {
      confirmedSats: coins.reduce((sum, c) => sum + c.valueSats, 0n),
      pendingSats: immatureSats + pending.reduce((sum, tx) => sum + tx.changeSats, 0n),
    };
  }

  /** The pending sends, then one row per transaction that made a coin the wallet holds now. */
  async transactions(): Promise<WalletTx[]> {
    const { coins, pending } = await this.scan();
    const byTxid = new Map<string, bigint>();
    for (const coin of coins) {
      byTxid.set(coin.txid, (byTxid.get(coin.txid) ?? 0n) + coin.valueSats);
    }
    return [
      ...pending.map((tx): WalletTx => ({ txid: tx.txid, chain: 'thunder', amountSats: tx.changeSats - tx.spentSats })),
      ...[...byTxid].map(([txid, amountSats]): WalletTx => ({ txid, chain: 'thunder', amountSats })),
    ];
  }

  async receiveAddress(): Promise<string> {
    const { nextIndex } = await this.scan();
    return this.account().address(nextIndex);
  }

  async previewSend(amountSats: bigint): Promise<SendPreview> {
    const { change } = this.select((await this.scan()).coins, amountSats + sideFeeSats);
    return { feeSats: sideFeeSats, totalSats: amountSats + sideFeeSats, changeSats: change };
  }

  async send(to: string, amountSats: bigint): Promise<string> {
    if (amountSats <= 0n) {
      throw new Error('the amount must be positive');
    }
    const { coins } = await this.scan();
    const address = parseAddress(to.trim());
    const picked = this.select(coins, amountSats + sideFeeSats);
    const account = this.account();
    return this.submit(account.transfer(picked.inputs, address, amountSats, account.address(firstThunderIndex)), picked);
  }

  async withdraw(l1Address: string, amountSats: bigint, feeSats: bigint, mainchainFeeSats: bigint): Promise<string> {
    if (amountSats <= 0n) {
      throw new Error('the amount must be positive');
    }
    const { coins } = await this.scan();
    const picked = this.select(coins, amountSats + feeSats + mainchainFeeSats);
    const account = this.account();
    const signed = account.withdraw(
      picked.inputs,
      { mainchainAddress: l1Address.trim(), amountSats, feeSats, mainchainFeeSats },
      account.address(firstThunderIndex),
    );
    return this.submit(signed, picked);
  }

  /** Largest first. */
  private select(coins: ThunderCoin[], neededSats: bigint): Picked {
    const sorted = [...coins].sort((a, b) => (a.valueSats === b.valueSats ? 0 : a.valueSats < b.valueSats ? 1 : -1));
    const inputs: ThunderInput[] = [];
    const ids: string[] = [];
    let total = 0n;
    for (const coin of sorted) {
      inputs.push({ utxo: coin.utxo, keyIndex: coin.keyIndex });
      ids.push(coin.id);
      total += coin.valueSats;
      if (total >= neededSats) {
        return { inputs, ids, totalSats: total, change: total - neededSats };
      }
    }
    throw new InsufficientFunds(neededSats, total);
  }

  private async submit(signed: ThunderSignedTransaction, picked: Picked): Promise<string> {
    const txid = await this.source.submitThunderTransaction(JSON.stringify(signed.transaction));
    if (txid !== signed.txid) {
      throw new Error(`the Thunder node took ${txid}, the wallet signed ${signed.txid}`);
    }
    await this.pendingStore.put({ txid, inputs: picked.ids, spentSats: picked.totalSats, changeSats: picked.change });
    return txid;
  }
}
