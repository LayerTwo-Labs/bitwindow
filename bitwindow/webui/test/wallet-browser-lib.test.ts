import { secp256k1 } from '@noble/curves/secp256k1.js';
import { sha256 } from '@noble/hashes/sha2.js';
import { address as btcAddress, networks, payments, Transaction } from 'bitcoinjs-lib';
import { describe, expect, it } from 'vitest';
import { BrowserWallet } from '@/lib/wallet/browser-wallet';
import { depositDestination, opReturnScript, treasuryScript } from '@/lib/wallet/deposit';
import { Bip84Account } from '@/lib/wallet/keys';
import { memoryPendingStore, ThunderAccount } from '@/lib/wallet/thunder';
import { walletNetwork, type WalletNetworkName } from '@/lib/wallet/network';
import { InsufficientFunds, WalletLocked } from '@/lib/wallet/types';
import { FakeChain, testMnemonic } from './wallet-chain';

async function setup(network: WalletNetworkName = 'signet', slots = [9]) {
  const account = await Bip84Account.fromMnemonic(testMnemonic, walletNetwork(network, { replayLockTime: network === 'ecash' ? replayLockTime : undefined }));
  const chain = new FakeChain();
  const wallet = new BrowserWallet(account, new ThunderAccount(new Uint8Array(64)), {
    source: chain,
    activeSlots: async () => slots,
  }, memoryPendingStore());
  const fund = (chainIndex: 0 | 1, index: number, sats: bigint, height = 100) => {
    const a = account.address(chainIndex, index);
    return chain.fund(a.address, a.script, sats, height);
  };
  return { account, chain, wallet, fund };
}

const replayLockTime = 499999998;
const sidechainAddress = 'sBRLCn1Jw8Mdpyx6LqDnUffcMdk';
const foreign = payments.p2wpkh({ hash: new Uint8Array(20).fill(7), network: networks.testnet }).address ?? '';

describe('BrowserWallet scan', () => {
  it('stops after 20 unused addresses in a row', async () => {
    const { account, chain, wallet, fund } = await setup();
    fund(0, 15, 10_000n);
    fund(0, 35, 10_000n);
    const { nextIndex } = await wallet.scan();
    expect(nextIndex).toEqual([36, 0]);
    const scanned = new Set(chain.listCalls.flat());
    expect(scanned.has(account.address(0, 59).address)).toBe(true);
    expect(scanned.has(account.address(0, 60).address)).toBe(false);
    expect(scanned.has(account.address(1, 19).address)).toBe(true);
    expect(scanned.has(account.address(1, 20).address)).toBe(false);
  });

  it('gives the balance, the history and the next receive address', async () => {
    const { account, wallet, fund } = await setup();
    fund(0, 0, 70_000n);
    fund(0, 1, 5_000n, 0);
    expect(await wallet.balance('l1')).toEqual({ confirmedSats: 70_000n, pendingSats: 5_000n });
    const txs = await wallet.transactions('l1');
    expect(txs.map((t) => t.amountSats)).toEqual([5_000n, 70_000n]);
    expect(txs[0].blockHeight).toBeUndefined();
    expect(txs[1]).toMatchObject({ chain: 'l1', blockHeight: 100, feeSats: undefined });
    expect(await wallet.receiveAddress('l1')).toBe(account.address(0, 2).address);
  });
});

describe('BrowserWallet send', () => {
  it('signs a send with change, the fee rate of the server and BIP125 inputs', async () => {
    const { account, chain, wallet, fund } = await setup();
    fund(0, 0, 100_000n);
    const to = foreign;
    const preview = await wallet.previewSend('l1', to, 40_000n);
    expect(preview).toEqual({ feeSats: 282n, totalSats: 40_282n, changeSats: 59_718n });
    const txid = await wallet.send('l1', to, 40_000n);
    const tx = Transaction.fromHex(chain.broadcasts[0]);
    expect(tx.getId()).toBe(txid);
    expect(tx.locktime).toBe(0);
    expect(tx.ins.map((i) => i.sequence)).toEqual([0xfffffffd]);
    expect(tx.outs.map((o) => o.value)).toEqual([40_000n, 59_718n]);
    expect(tx.outs[0].script).toEqual(btcAddress.toOutputScript(to, account.network.params));
    expect(tx.outs[1].script).toEqual(account.address(1, 0).script);
    expect(tx.virtualSize()).toBeLessThanOrEqual(141);
  });

  it('stamps the eCash replay locktime', async () => {
    const { chain, wallet, fund } = await setup('ecash');
    fund(0, 0, 100_000n);
    await wallet.send('l1', 'bc1qnjg0jd8228aq7egyzacy8cys3knf9xvrerkf9g', 10_000n, 1);
    expect(Transaction.fromHex(chain.broadcasts[0]).locktime).toBe(replayLockTime);
  });

  it('refuses an address of another network, dust and a send it cannot pay', async () => {
    const { wallet, fund } = await setup();
    fund(0, 0, 1_000n);
    await expect(wallet.send('l1', 'bc1qnjg0jd8228aq7egyzacy8cys3knf9xvrerkf9g', 500n)).rejects.toThrow();
    await expect(wallet.send('l1', 'tb1q6rz28mcfaxtmd6v789l9rrlrusdprr9pqcpvkl', 100n)).rejects.toThrow('at least 294');
    await expect(wallet.send('l1', 'tb1q6rz28mcfaxtmd6v789l9rrlrusdprr9pqcpvkl', 900n)).rejects.toBeInstanceOf(
      InsufficientFunds,
    );
  });

  it('refuses a coin whose value differs from its raw transaction', async () => {
    const { chain, wallet, fund } = await setup();
    const utxo = fund(0, 0, 100_000n);
    utxo.valueSats = 900_000n;
    await expect(wallet.send('l1', 'tb1q6rz28mcfaxtmd6v789l9rrlrusdprr9pqcpvkl', 10_000n)).rejects.toThrow(
      'differs from its raw transaction',
    );
    expect(chain.broadcasts).toHaveLength(0);
  });
});

describe('BrowserWallet spends', () => {
  it('runs overlapping spends one after the other, so they spend different coins', async () => {
    const { chain, wallet, fund } = await setup();
    fund(0, 0, 100_000n);
    fund(0, 1, 90_000n);
    const spent = (hex: string) => {
      const tx = Transaction.fromHex(hex);
      for (const input of tx.ins) {
        const txid = Buffer.from(input.hash).reverse().toString('hex');
        chain.utxos.splice(
          chain.utxos.findIndex((u) => u.txid === txid && u.vout === input.index),
          1,
        );
      }
    };
    const broadcast = chain.broadcast.bind(chain);
    chain.broadcast = async (hex) => {
      spent(hex);
      return broadcast(hex);
    };
    await Promise.all([wallet.send('l1', foreign, 50_000n, 1), wallet.send('l1', foreign, 50_000n, 1)]);
    const inputs = chain.broadcasts.map((hex) => Buffer.from(Transaction.fromHex(hex).ins[0].hash).toString('hex'));
    expect(new Set(inputs).size).toBe(2);
  });
});

describe('BrowserWallet deposit', () => {
  it('lays out the deposit as the orchestrator does: treasury, OP_RETURN address, change', async () => {
    const { account, chain, wallet, fund } = await setup('ecash');
    fund(0, 0, 200_000n);
    const checksum = Buffer.from(sha256(new TextEncoder().encode(`s9_${sidechainAddress}_`)).slice(0, 3)).toString(
      'hex',
    );
    await wallet.depositToSidechain(9, `s9_${sidechainAddress}_${checksum}`, 100_000n, 1000n);
    const tx = Transaction.fromHex(chain.broadcasts[0]);
    expect(tx.outs).toHaveLength(3);
    expect(Buffer.from(tx.outs[0].script)).toEqual(Buffer.from([0xb7, 0x01, 9, 0x51]));
    expect(tx.outs[0].value).toBe(100_000n);
    expect(Buffer.from(tx.outs[1].script)).toEqual(
      Buffer.concat([Buffer.from([0x6a, sidechainAddress.length]), Buffer.from(sidechainAddress)]),
    );
    expect(tx.outs[1].value).toBe(0n);
    expect(tx.outs[2].value).toBe(99_000n);
    expect(tx.outs[2].script).toEqual(account.address(1, 0).script);
    expect(tx.locktime).toBe(replayLockTime);
  });

  it('uses OP_NOP5 off eCash', async () => {
    const { chain, wallet, fund } = await setup('signet');
    fund(0, 0, 200_000n);
    await wallet.depositToSidechain(9, sidechainAddress, 100_000n, 1000n);
    expect(Buffer.from(Transaction.fromHex(chain.broadcasts[0]).outs[0].script)).toEqual(
      Buffer.from([0xb4, 0x01, 9, 0x51]),
    );
  });

  it('refuses an inactive slot and a bad request', async () => {
    const { chain, wallet, fund } = await setup('ecash', [2]);
    fund(0, 0, 200_000n);
    await expect(wallet.depositToSidechain(9, sidechainAddress, 100_000n, 1000n)).rejects.toThrow(
      'slot 9 holds no active sidechain',
    );
    await expect(wallet.depositToSidechain(2, sidechainAddress, 0n, 1000n)).rejects.toThrow('amount_sats');
    await expect(wallet.depositToSidechain(2, sidechainAddress, 1n, 0n)).rejects.toThrow('fee_sats');
    await expect(wallet.depositToSidechain(256, sidechainAddress, 1n, 1n)).rejects.toThrow('slot must be 0-255');
    expect(chain.broadcasts).toHaveLength(0);
  });
});

describe('deposit scripts', () => {
  it('pushes the slot as one byte for every slot', () => {
    for (let slot = 0; slot <= 255; slot++) {
      expect([...treasuryScript(0xb7, slot)]).toEqual([0xb7, 0x01, slot, 0x51]);
    }
  });

  it('writes OP_PUSHDATA1 for data of 76 bytes and more', () => {
    expect([...opReturnScript(new Uint8Array(75))].slice(0, 2)).toEqual([0x6a, 75]);
    expect([...opReturnScript(new Uint8Array(80))].slice(0, 3)).toEqual([0x6a, 0x4c, 80]);
  });

  it('unwraps destinations as the orchestrator does', () => {
    expect(depositDestination(9, sidechainAddress)).toBe(sidechainAddress);
    expect(depositDestination(9, `s9_${sidechainAddress}`)).toBe(sidechainAddress);
    expect(() => depositDestination(9, `s9_${sidechainAddress}_ffffff`)).toThrow('checksum mismatch');
    expect(() => depositDestination(9, `s9_${sidechainAddress}_15d2709cfa25`)).toThrow('checksum mismatch');
    expect(() => depositDestination(9, `s5_${sidechainAddress}`)).toThrow('slot');
    expect(() => depositDestination(9, 's9__abcdef')).toThrow('no address');
    expect(() => depositDestination(9, 'hello_sidechain')).toThrow();
    expect(() => depositDestination(9, 's9_a_b_c')).toThrow();
    expect(() => depositDestination(8, 'Exception: Solana is not running.')).toThrow('only letters');
    expect(() => depositDestination(8, 'a'.repeat(81))).toThrow('the limit is 80');
  });
});

describe('BrowserWallet messages and limits', () => {
  it('signs a message with the key of a wallet address', async () => {
    const { account, wallet, fund } = await setup();
    fund(0, 0, 1_000n);
    const signature = await wallet.signMessage('l1', ' tb1q6rz28mcfaxtmd6v789l9rrlrusdprr9pqcpvkl ', 'proof of funds');
    expect(signature).toBe('KGpyhikj6zHeOb3mcq4dtyqa0CIOI5CGQ7mxEkao3PYpfuBVFxVh4MDh6kPTtob7yw+qm4JLmODIAmVLP7I2Ey8=');
    expect(secp256k1.getPublicKey(account.privateKey(0, 0))).toEqual(account.address(0, 0).publicKey);
    await expect(wallet.signMessage('l1', foreign, 'x')).rejects.toThrow(
      'not in the wallet',
    );
  });

  it('refuses every call after lock', async () => {
    const { wallet } = await setup();
    wallet.lock();
    expect(wallet.isUnlocked()).toBe(false);
    await expect(wallet.receiveAddress('l1')).rejects.toBeInstanceOf(WalletLocked);
  });
});
