import { describe, expect, it } from 'vitest';
import { changeDustSats, dustSats, selectCoins, spendOrder, txVBytes, type Coin } from '@/lib/wallet/coins';
import { accountPath, Bip84Account } from '@/lib/wallet/keys';
import { signP2wpkhMessage } from '@/lib/wallet/message';
import { catalogReplayLockTime, walletNetwork } from '@/lib/wallet/network';
import { testMnemonic } from './wallet-chain';

describe('Bip84Account', () => {
  it('derives the BIP84 test vectors on mainnet parameters', async () => {
    const account = await Bip84Account.fromMnemonic(testMnemonic, walletNetwork('mainnet'));
    expect(account.address(0, 0).address).toBe('bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu');
    expect(account.address(0, 1).address).toBe('bc1qnjg0jd8228aq7egyzacy8cys3knf9xvrerkf9g');
    expect(account.address(1, 0).address).toBe('bc1q8c6fshw2dlwun7ekn9qwf37cu2rn755upcp6el');
  });

  it('derives eCash keys as the desktop wallet does: mainnet parameters, coin type 0', async () => {
    const network = walletNetwork('ecash', { replayLockTime: 499999998 });
    expect(accountPath(network)).toBe("m/84'/0'/0'");
    const account = await Bip84Account.fromMnemonic(testMnemonic, network);
    expect(account.address(0, 0).address).toBe('bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu');
  });

  it('derives signet keys under coin type 1', async () => {
    const account = await Bip84Account.fromMnemonic(testMnemonic, walletNetwork('signet'));
    const first = account.address(0, 0);
    expect(first.address).toBe('tb1q6rz28mcfaxtmd6v789l9rrlrusdprr9pqcpvkl');
    expect(Buffer.from(account.privateKey(0, 0)).toString('hex')).toBe(
      'a9c4134b73560f43fc5c081e5c1daa7ce068adc806d80e1f37cb658e0fea4c8d',
    );
    expect(account.find(first.address)).toEqual(first);
  });

  it('forgets the keys on wipe', async () => {
    const account = await Bip84Account.fromMnemonic(testMnemonic, walletNetwork('signet'));
    const { address } = account.address(0, 0);
    account.wipe();
    expect(account.find(address)).toBeUndefined();
    expect(() => account.privateKey(0, 0)).toThrow();
  });
});

describe('walletNetwork', () => {
  it('takes the replay locktime of the catalog for eCash', () => {
    expect(() => walletNetwork('ecash')).toThrow('replay locktime');
    expect(walletNetwork('ecash', { replayLockTime: 499999998 }).replayLockTime).toBe(499999998);
    expect(catalogReplayLockTime({ replay_lock_time: 499999998 })).toBe(499999998);
    expect(catalogReplayLockTime({})).toBe(499999999);
    expect(walletNetwork('signet').replayLockTime).toBeNull();
  });

  it('takes OP_NOP8 on eCash and on regtest with an eCash node', () => {
    expect(walletNetwork('ecash', { replayLockTime: 1 }).opDrivechain).toBe(0xb7);
    expect(walletNetwork('regtest', { ecashNode: true }).opDrivechain).toBe(0xb7);
    expect(walletNetwork('regtest').opDrivechain).toBe(0xb4);
    expect(walletNetwork('signet').opDrivechain).toBe(0xb4);
  });
});

describe('signP2wpkhMessage', () => {
  it('gives the signature of the desktop signer for the BIP84 vector key', () => {
    const key = Buffer.from('a9c4134b73560f43fc5c081e5c1daa7ce068adc806d80e1f37cb658e0fea4c8d', 'hex');
    expect(signP2wpkhMessage(key, 'proof of funds')).toBe(
      'KGpyhikj6zHeOb3mcq4dtyqa0CIOI5CGQ7mxEkao3PYpfuBVFxVh4MDh6kPTtob7yw+qm4JLmODIAmVLP7I2Ey8=',
    );
  });
});

function coin(valueSats: bigint, blockHeight = 10, vout = 0): Coin {
  return { txid: 'aa'.repeat(32), vout, valueSats, address: 'a', blockHeight };
}

describe('coin selection', () => {
  it('sizes a P2WPKH transaction', () => {
    expect(txVBytes(1, [22, 22])).toBe(141);
    expect(txVBytes(2, [4, 18, 22])).toBe(10 + 2 * 68 + 13 + 27 + 31 + 1);
  });

  it('gives the Core dust limits', () => {
    expect(dustSats(Uint8Array.from([0x00, 0x14, ...new Uint8Array(20)]))).toBe(294n);
    expect(dustSats(Uint8Array.from([0x76, 0xa9, 0x14, ...new Uint8Array(20), 0x88, 0xac]))).toBe(546n);
    expect(dustSats(Uint8Array.from([0x6a, 0x01, 0x41]))).toBe(0n);
  });

  it('spends confirmed coins first, then the largest', () => {
    const order = spendOrder([coin(5n, 0, 0), coin(1n, 10, 1), coin(9n, 10, 2)]);
    expect(order.map((c) => c.vout)).toEqual([2, 1, 0]);
  });

  it('adds change at a fee rate', () => {
    const picked = selectCoins([coin(100_000n)], [{ valueSats: 50_000n, scriptLength: 22 }], { satPerVByte: 2 });
    expect(picked).toEqual({ inputs: [coin(100_000n)], feeSats: 282n, changeSats: 100_000n - 50_000n - 282n });
  });

  it('gives change below dust to the fee', () => {
    const picked = selectCoins([coin(50_500n)], [{ valueSats: 50_000n, scriptLength: 22 }], { satPerVByte: 1 });
    expect(picked?.changeSats).toBe(0n);
    expect(picked?.feeSats).toBe(500n);
    expect(changeDustSats).toBe(546n);
  });

  it('adds coins until they pay', () => {
    const picked = selectCoins(
      [coin(30_000n, 10, 0), coin(30_000n, 10, 1), coin(30_000n, 10, 2)],
      [{ valueSats: 50_000n, scriptLength: 22 }],
      { satPerVByte: 1 },
    );
    expect(picked?.inputs.length).toBe(2);
  });

  it('keeps a fixed fee and puts the rest in change', () => {
    const picked = selectCoins([coin(200_000n)], [{ valueSats: 100_000n, scriptLength: 4 }], { fixedSats: 1000n });
    expect(picked).toEqual({ inputs: [coin(200_000n)], feeSats: 1000n, changeSats: 99_000n });
  });

  it('returns null when the coins cannot pay', () => {
    expect(selectCoins([coin(1000n)], [{ valueSats: 1000n, scriptLength: 22 }], { satPerVByte: 1 })).toBeNull();
  });
});
