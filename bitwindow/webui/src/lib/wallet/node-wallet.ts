import { createClient, type Transport } from '@connectrpc/connect';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { parseThunderCoins } from '@/lib/chain-coins';
import { depositFeeSats } from '@/lib/deposit';
import { groupTransactions } from '@/lib/l1';
import { sidechainConfirmations, sideFeeSats } from '@/lib/sidechains';
import { defaultFeeTarget, minFeeRate } from '@/lib/wallet/fees';
import type { ChainCoin, ChainId, SendPreview, Wallet, WalletBalance, WalletTx } from '@/lib/wallet/types';

export type NodeTransports = { drivechaind: Transport; bitwindowd: Transport };

/** The wallet of the BitWindow node, through its WalletManagerService, WalletService and Thunder calls. */
export class NodeWallet implements Wallet {
  readonly kind = 'node';
  private readonly manager;
  private readonly wallet;
  private readonly thunder;
  private state = WalletState.UNSPECIFIED;
  private activeWalletId = '';

  private constructor(transports: NodeTransports) {
    this.manager = createClient(WalletManagerService, transports.drivechaind);
    this.thunder = createClient(ThunderService, transports.drivechaind);
    this.wallet = createClient(WalletService, transports.bitwindowd);
  }

  /** A node wallet with its lock state read once. */
  static async connect(transports: NodeTransports): Promise<NodeWallet> {
    const wallet = new NodeWallet(transports);
    await wallet.refreshStatus();
    return wallet;
  }

  /** Reads the lock state and the active wallet again. isUnlocked gives the last state read. */
  async refreshStatus(): Promise<void> {
    const status = await this.manager.getWalletStatus({});
    this.state = status.state;
    this.activeWalletId = status.activeWalletId;
  }

  isUnlocked(): boolean {
    return this.state === WalletState.UNLOCKED;
  }

  async balance(chain: ChainId): Promise<WalletBalance> {
    if (chain === 'thunder') {
      const b = await this.thunder.getBalance({});
      return { confirmedSats: b.availableSats, pendingSats: b.totalSats - b.availableSats, maturingSats: 0n };
    }
    const b = await this.manager.getBalance({});
    return {
      confirmedSats: BigInt(Math.round(b.confirmedSats)),
      pendingSats: BigInt(Math.round(b.unconfirmedSats)),
      maturingSats: BigInt(Math.round(b.immatureSats)),
    };
  }

  async transactions(chain: ChainId): Promise<WalletTx[]> {
    if (chain === 'thunder') {
      const res = await this.thunder.listWalletTransactions({});
      return res.transactions.map((tx) => ({
        txid: tx.txid,
        chain,
        amountSats: tx.valueSats,
        feeSats: tx.feeSats,
        blockHeight: tx.blockHeight > 0 ? tx.blockHeight : undefined,
        time: tx.blockTime > 0n ? Number(tx.blockTime) : undefined,
        confirmed: tx.confirmed,
        confirmations: sidechainConfirmations(tx, res.tipHeight),
      }));
    }
    const entries = (await this.manager.listTransactions({ count: 0x7fffffff })).transactions;
    return groupTransactions(entries).map((tx) => ({
      txid: tx.txid,
      chain,
      amountSats: tx.netSats,
      feeSats: tx.feeSats,
      blockHeight: tx.blockHeight > 0 ? tx.blockHeight : undefined,
      time: Math.floor(tx.time.getTime() / 1000) || undefined,
      confirmed: tx.confirmations > 0,
      confirmations: Math.max(tx.confirmations, 0),
    }));
  }

  async coins(_chain: 'thunder'): Promise<ChainCoin[]> {
    return parseThunderCoins((await this.thunder.getWalletUtxos({})).utxosJson);
  }

  async receiveAddress(chain: ChainId): Promise<string> {
    if (chain === 'thunder') {
      return (await this.thunder.getNewAddress({})).address;
    }
    return (await this.manager.getNewAddress({})).address;
  }

  /** For Thunder the fee is the fixed sidechain fee and changeSats is 0: the node picks the coins at send. */
  async previewSend(chain: ChainId, to: string, amountSats: bigint, feeRateSatVb?: number): Promise<SendPreview> {
    if (chain === 'thunder') {
      return { feeSats: sideFeeSats, totalSats: amountSats + sideFeeSats, changeSats: 0n };
    }
    const res = await this.manager.previewSend({
      destinations: { [to]: amountSats },
      feeRateSatPerVbyte: await this.feeRate(feeRateSatVb),
    });
    const feeSats = res.feeSats;
    return {
      feeSats,
      totalSats: amountSats + feeSats,
      changeSats: res.outputs.find((o) => o.isChange)?.amountSats ?? 0n,
    };
  }

  async send(chain: ChainId, to: string, amountSats: bigint, feeRateSatVb?: number): Promise<string> {
    if (chain === 'thunder') {
      return (await this.thunder.transfer({ address: to, amountSats, feeSats: sideFeeSats })).txid;
    }
    const res = await this.manager.sendTransaction({
      destinations: { [to]: amountSats },
      feeRateSatPerVbyte: await this.feeRate(feeRateSatVb),
    });
    return res.txid;
  }

  /** The node prices a deposit by its fixed size; changeSats is 0. */
  async previewDeposit(
    _slot: number,
    _sidechainAddress: string,
    amountSats: bigint,
    feeRateSatVb?: number,
  ): Promise<SendPreview> {
    const feeSats = depositFeeSats(await this.feeRate(feeRateSatVb));
    return { feeSats, totalSats: amountSats + feeSats, changeSats: 0n };
  }

  async depositToSidechain(
    slot: number,
    sidechainAddress: string,
    amountSats: bigint,
    feeRateSatVb?: number,
  ): Promise<string> {
    const feeSats = depositFeeSats(await this.feeRate(feeRateSatVb));
    return (await this.manager.createDeposit({ slot, destination: sidechainAddress, amountSats, feeSats })).txid;
  }

  async withdrawFromSidechain(
    _chain: 'thunder',
    l1Address: string,
    amountSats: bigint,
    feeSats: bigint,
    mainchainFeeSats: bigint,
  ): Promise<string> {
    return (
      await this.thunder.withdraw({ address: l1Address, amountSats, sideFeeSats: feeSats, mainFeeSats: mainchainFeeSats })
    ).txid;
  }

  async signMessage(chain: ChainId, address: string, message: string): Promise<string> {
    if (chain === 'thunder') {
      throw new Error('the Thunder node cannot sign messages');
    }
    await this.refreshStatus();
    if (!this.activeWalletId) {
      throw new Error('no active wallet');
    }
    return (await this.wallet.signMessage({ walletId: this.activeWalletId, message, address: address.trim() })).signature;
  }

  private async feeRate(feeRateSatVb?: number): Promise<number> {
    if (feeRateSatVb !== undefined) {
      return feeRateSatVb;
    }
    const estimate = await this.manager.estimateFee({ confTarget: defaultFeeTarget });
    return Math.max(minFeeRate, estimate.satPerVbyte);
  }
}

/** The node wallet as a `Wallet`, with its lock state read once. */
export function connectNodeWallet(transports: NodeTransports): Promise<Wallet> {
  return NodeWallet.connect(transports);
}
