import { HDKey } from '@scure/bip32';
import { mnemonicToSeed } from '@scure/bip39';
import { payments } from 'bitcoinjs-lib';
import type { WalletNetwork } from '@/lib/wallet/network';

/** 0 is the receive chain, 1 the change chain. */
export type KeyChain = 0 | 1;

export type DerivedAddress = {
  chain: KeyChain;
  index: number;
  address: string;
  publicKey: Uint8Array;
  script: Uint8Array;
};

/** The BIP84 account path of a network. */
export function accountPath(network: WalletNetwork): string {
  return `m/84'/${network.coinType}'/0'`;
}

/** The first BIP84 account of a seed, with a cache of derived addresses. */
export class Bip84Account {
  private readonly cache = new Map<string, DerivedAddress>();
  private readonly chains: [HDKey, HDKey];
  private readonly byAddress = new Map<string, DerivedAddress>();

  constructor(
    private readonly account: HDKey,
    readonly network: WalletNetwork,
  ) {
    this.chains = [account.deriveChild(0), account.deriveChild(1)];
  }

  static async fromMnemonic(mnemonic: string, network: WalletNetwork): Promise<Bip84Account> {
    return Bip84Account.fromSeed(await mnemonicToSeed(mnemonic), network);
  }

  /** The account of a 64-byte BIP39 seed. */
  static fromSeed(seed: Uint8Array, network: WalletNetwork): Bip84Account {
    return new Bip84Account(HDKey.fromMasterSeed(seed).derive(accountPath(network)), network);
  }

  address(chain: KeyChain, index: number): DerivedAddress {
    const id = `${chain}/${index}`;
    const known = this.cache.get(id);
    if (known) {
      return known;
    }
    const key = this.chains[chain].deriveChild(index);
    if (!key.publicKey) {
      throw new Error(`no public key at ${id}`);
    }
    const payment = payments.p2wpkh({ pubkey: key.publicKey, network: this.network.params });
    if (!payment.address || !payment.output) {
      throw new Error(`no P2WPKH address at ${id}`);
    }
    const derived = { chain, index, address: payment.address, publicKey: key.publicKey, script: payment.output };
    this.cache.set(id, derived);
    this.byAddress.set(derived.address, derived);
    return derived;
  }

  /** The derived address entry of an address, or undefined when the account did not derive it. */
  find(address: string): DerivedAddress | undefined {
    return this.byAddress.get(address);
  }

  privateKey(chain: KeyChain, index: number): Uint8Array {
    const key = this.chains[chain].deriveChild(index).privateKey;
    if (!key) {
      throw new Error(`no private key at ${chain}/${index}`);
    }
    return key;
  }

  wipe(): void {
    this.account.wipePrivateData();
    for (const chain of this.chains) {
      chain.wipePrivateData();
    }
    this.cache.clear();
    this.byAddress.clear();
  }
}
