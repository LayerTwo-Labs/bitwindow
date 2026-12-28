import { address as btcAddress } from 'bitcoinjs-lib';
import type { AddressTransaction } from '@/gen/orchestrator/v1/address_pb';
import { type Coin, dustSats, type FeeRule, selectCoins } from '@/lib/wallet/coins';
import { depositDestination, opReturnScript, treasuryScript } from '@/lib/wallet/deposit';
import type { Bip84Account, KeyChain } from '@/lib/wallet/keys';
import { signP2wpkhMessage } from '@/lib/wallet/message';
import type { AddressSource } from '@/lib/wallet/source';
import { type PendingThunderStore, type ThunderAccount, ThunderChain } from '@/lib/wallet/thunder';
import { signTransaction, type TxOutput } from '@/lib/wallet/transaction';
import {
  type ChainId,
  InsufficientFunds,
  type SendPreview,
  type Wallet,
  type WalletBalance,
  WalletLocked,
  type WalletTx,
} from '@/lib/wallet/types';

export const gapLimit = 20;

/** The confirmation target of a send with no fee rate. */
export const defaultFeeTarget = 1;

/** The lowest fee rate the wallet sends at. */
export const minFeeRate = 1;

export type BrowserWalletDeps = {
  source: AddressSource;
  /** The slots that hold an active sidechain. A deposit to another slot is refused. */
  activeSlots: () => Promise<number[]>;
};

/** What a gap-limit scan of both key chains found. */
export type ScanResult = {
  transactions: AddressTransaction[];
  coins: Coin[];
  /** The first unused index of the receive and the change chain. */
  nextIndex: [number, number];
};

type Plan = { inputs: Coin[]; outputs: TxOutput[]; feeSats: bigint; changeSats: bigint };

/** An L1 and Thunder wallet whose keys exist only in this browser. Its chain data comes from the orchestrator AddressService. */
export class BrowserWallet implements Wallet {
  readonly kind = 'browser';
  private account: Bip84Account | null;
  private thunderAccount: ThunderAccount | null;
  private readonly thunder: ThunderChain;
  private scanning: Promise<ScanResult> | null = null;
  private spending: Promise<unknown> = Promise.resolve();

  constructor(
    account: Bip84Account,
    thunderAccount: ThunderAccount,
    private readonly deps: BrowserWalletDeps,
    thunderPending: PendingThunderStore,
  ) {
    this.account = account;
    this.thunderAccount = thunderAccount;
    this.thunder = new ThunderChain(() => {
      if (!this.thunderAccount) {
        throw new WalletLocked();
      }
      return this.thunderAccount;
    }, deps.source, thunderPending);
  }

  isUnlocked(): boolean {
    return this.account !== null;
  }

  /** Wipes the keys from memory. */
  lock(): void {
    this.account?.wipe();
    this.account = null;
    this.thunderAccount?.wipe();
    this.thunderAccount = null;
  }

  private keys(): Bip84Account {
    if (!this.account) {
      throw new WalletLocked();
    }
    return this.account;
  }

  /** Scans both key chains until gapLimit addresses in a row have no transaction. Parallel calls share one scan. */
  scan(): Promise<ScanResult> {
    if (!this.scanning) {
      this.scanning = this.runScan().finally(() => {
        this.scanning = null;
      });
    }
    return this.scanning;
  }

  private async runScan(): Promise<ScanResult> {
    const account = this.keys();
    const chains = await Promise.all(([0, 1] as const).map((chain) => this.scanChain(account, chain)));
    const byTxid = new Map<string, AddressTransaction>();
    for (const tx of chains.flatMap((c) => c.transactions)) {
      const known = byTxid.get(tx.txid);
      if (known) {
        known.amounts.push(...tx.amounts);
      } else {
        byTxid.set(tx.txid, { ...tx, amounts: [...tx.amounts] });
      }
    }
    const used = chains.flatMap((c, chain) =>
      Array.from({ length: c.nextIndex }, (_, i) => account.address(chain as KeyChain, i).address),
    );
    const utxos = used.length > 0 ? await this.deps.source.listUtxos(used) : [];
    const coins = utxos.map((u) => {
      if (!account.find(u.address)) {
        throw new Error(`the server gave a coin at ${u.address}, which is not a wallet address`);
      }
      return { txid: u.txid, vout: u.vout, valueSats: u.valueSats, address: u.address, blockHeight: u.blockHeight };
    });
    return { transactions: [...byTxid.values()], coins, nextIndex: [chains[0].nextIndex, chains[1].nextIndex] };
  }

  private async scanChain(
    account: Bip84Account,
    chain: KeyChain,
  ): Promise<{ transactions: AddressTransaction[]; nextIndex: number }> {
    const transactions: AddressTransaction[] = [];
    let nextIndex = 0;
    for (let start = 0; start - nextIndex < gapLimit; start += gapLimit) {
      const batch = Array.from({ length: gapLimit }, (_, i) => account.address(chain, start + i));
      const found = await this.deps.source.listTransactions(batch.map((a) => a.address));
      const touched = new Set(found.flatMap((tx) => tx.amounts.map((a) => a.address)));
      for (const derived of batch) {
        if (touched.has(derived.address)) {
          nextIndex = derived.index + 1;
        }
      }
      transactions.push(...found);
    }
    return { transactions, nextIndex };
  }

  async balance(chain: ChainId): Promise<WalletBalance> {
    if (chain === 'thunder') {
      return this.thunder.balance();
    }
    const { coins } = await this.scan();
    let confirmedSats = 0n;
    let pendingSats = 0n;
    for (const coin of coins) {
      if (coin.blockHeight > 0) {
        confirmedSats += coin.valueSats;
      } else {
        pendingSats += coin.valueSats;
      }
    }
    return { confirmedSats, pendingSats };
  }

  async transactions(chain: ChainId): Promise<WalletTx[]> {
    if (chain === 'thunder') {
      return this.thunder.transactions();
    }
    const { transactions } = await this.scan();
    return transactions.map(toWalletTx).sort(newestFirst);
  }

  async receiveAddress(chain: ChainId): Promise<string> {
    if (chain === 'thunder') {
      return this.thunder.receiveAddress();
    }
    const { nextIndex } = await this.scan();
    return this.keys().address(0, nextIndex[0]).address;
  }

  /** Thunder takes the fixed sidechain fee and no fee rate. */
  async previewSend(chain: ChainId, to: string, amountSats: bigint, feeRateSatVb?: number): Promise<SendPreview> {
    if (chain === 'thunder') {
      return this.thunder.previewSend(amountSats);
    }
    const plan = await this.planSend(to, amountSats, feeRateSatVb);
    return { feeSats: plan.feeSats, totalSats: amountSats + plan.feeSats, changeSats: plan.changeSats };
  }

  async send(chain: ChainId, to: string, amountSats: bigint, feeRateSatVb?: number): Promise<string> {
    if (chain === 'thunder') {
      return this.oneSpend(() => this.thunder.send(to, amountSats));
    }
    return this.oneSpend(async () => this.signAndBroadcast(await this.planSend(to, amountSats, feeRateSatVb)));
  }

  async depositToSidechain(slot: number, sidechainAddress: string, amountSats: bigint, feeSats: bigint): Promise<string> {
    if (amountSats <= 0n) {
      throw new Error('amount_sats must be positive');
    }
    if (feeSats <= 0n) {
      throw new Error('fee_sats must be positive');
    }
    if (!Number.isInteger(slot) || slot < 0 || slot > 255) {
      throw new Error('slot must be 0-255');
    }
    const destination = depositDestination(slot, sidechainAddress);
    if (!(await this.deps.activeSlots()).includes(slot)) {
      throw new Error(`slot ${slot} holds no active sidechain`);
    }
    const account = this.keys();
    const outputs = [
      { script: treasuryScript(account.network.opDrivechain, slot), valueSats: amountSats },
      { script: opReturnScript(new TextEncoder().encode(destination)), valueSats: 0n },
    ];
    return this.oneSpend(async () => this.signAndBroadcast(await this.plan(outputs, { fixedSats: feeSats })));
  }

  async withdrawFromSidechain(
    _chain: 'thunder',
    l1Address: string,
    amountSats: bigint,
    feeSats: bigint,
    mainchainFeeSats: bigint,
  ): Promise<string> {
    btcAddress.toOutputScript(l1Address.trim(), this.keys().network.params);
    return this.oneSpend(() => this.thunder.withdraw(l1Address, amountSats, feeSats, mainchainFeeSats));
  }

  async signMessage(chain: ChainId, address: string, message: string): Promise<string> {
    if (chain === 'thunder') {
      throw new Error('the browser wallet signs messages only on L1');
    }
    const trimmed = address.trim();
    if (trimmed === '') {
      throw new Error('address is required');
    }
    await this.scan();
    const account = this.keys();
    const owner = account.find(trimmed);
    if (!owner) {
      throw new Error(`the address ${trimmed} is not in the wallet`);
    }
    return signP2wpkhMessage(account.privateKey(owner.chain, owner.index), message);
  }

  /** Runs spends one after the other, so a spend selects coins after the broadcast of the one before. */
  private oneSpend(run: () => Promise<string>): Promise<string> {
    const next = this.spending.then(run, run);
    this.spending = next.catch(() => {});
    return next;
  }

  private async feeRate(feeRateSatVb?: number): Promise<number> {
    if (feeRateSatVb !== undefined) {
      if (!(feeRateSatVb >= minFeeRate)) {
        throw new Error(`the fee rate must be at least ${minFeeRate} sat/vB`);
      }
      return feeRateSatVb;
    }
    const [estimate] = await this.deps.source.feeEstimates([defaultFeeTarget]);
    return Math.max(minFeeRate, estimate?.satPerVbyte ?? 0);
  }

  private async planSend(to: string, amountSats: bigint, feeRateSatVb?: number): Promise<Plan> {
    if (amountSats <= 0n) {
      throw new Error('the amount must be positive');
    }
    const script = btcAddress.toOutputScript(to.trim(), this.keys().network.params);
    if (amountSats < dustSats(script)) {
      throw new Error(`the amount must be at least ${dustSats(script)} sats`);
    }
    return this.plan([{ script, valueSats: amountSats }], { satPerVByte: await this.feeRate(feeRateSatVb) });
  }

  private async plan(outputs: TxOutput[], fee: FeeRule): Promise<Plan> {
    const { coins, nextIndex } = await this.scan();
    const selection = selectCoins(
      coins,
      outputs.map((o) => ({ valueSats: o.valueSats, scriptLength: o.script.length })),
      fee,
    );
    if (!selection) {
      const needed = outputs.reduce((sum, o) => sum + o.valueSats, 0n) + ('fixedSats' in fee ? fee.fixedSats : 0n);
      throw new InsufficientFunds(
        needed,
        coins.reduce((sum, c) => sum + c.valueSats, 0n),
      );
    }
    const all = [...outputs];
    if (selection.changeSats > 0n) {
      all.push({ script: this.keys().address(1, nextIndex[1]).script, valueSats: selection.changeSats });
    }
    return { inputs: selection.inputs, outputs: all, feeSats: selection.feeSats, changeSats: selection.changeSats };
  }

  private async signAndBroadcast(plan: Plan): Promise<string> {
    const account = this.keys();
    const txids = [...new Set(plan.inputs.map((c) => c.txid))];
    const hexes = await Promise.all(txids.map((txid) => this.deps.source.transactionHex(txid)));
    const tx = signTransaction({
      account,
      inputs: plan.inputs,
      outputs: plan.outputs,
      locktime: account.network.replayLockTime ?? 0,
      prevTxHex: new Map(txids.map((txid, i) => [txid, hexes[i]])),
    });
    const txid = await this.deps.source.broadcast(tx.toHex());
    if (txid !== tx.getId()) {
      throw new Error(`the server broadcast ${txid}, the wallet signed ${tx.getId()}`);
    }
    return txid;
  }
}

function toWalletTx(tx: AddressTransaction): WalletTx {
  const received = tx.amounts.reduce((sum, a) => sum + a.receivedSats, 0n);
  const sent = tx.amounts.reduce((sum, a) => sum + a.sentSats, 0n);
  return {
    txid: tx.txid,
    chain: 'l1',
    amountSats: received - sent,
    feeSats: sent > 0n ? tx.feeSats : undefined,
    blockHeight: tx.blockHeight > 0 ? tx.blockHeight : undefined,
    time: tx.blockTime > 0n ? Number(tx.blockTime) : undefined,
  };
}

function newestFirst(a: WalletTx, b: WalletTx): number {
  return (b.blockHeight ?? Number.MAX_SAFE_INTEGER) - (a.blockHeight ?? Number.MAX_SAFE_INTEGER);
}
