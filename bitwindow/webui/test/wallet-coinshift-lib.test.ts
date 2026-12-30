// @vitest-environment node

import { readFile } from 'node:fs/promises';
import { create, toBinary } from '@bufbuild/protobuf';
import { IDBFactory } from 'fake-indexeddb';
import { beforeAll, describe, expect, it } from 'vitest';
import { SwapState as NodeSwapState } from '@/gen/coinshift/v1/coinshift_pb';
import { Chain, UtxoSchema } from '@/gen/web/v1/chain_pb';
import { ListSwapsResponseSchema, SwapSchema, SwapState } from '@/gen/web/v1/coinshift_pb';
import { WalletSeedSchema } from '@/gen/web/v1/wallet_data_pb';
import { InsufficientFunds, indexedDbChatKeys, indexedDbDeviceKeys, signIn, type VaultDeps } from '@/lib/wallet';
import { coinshiftAddressText, nodeSwaps } from '@/lib/wallet/browser-coinshift';
import { fromHex, toHex } from '@/lib/wallet/bytes';
import { coinshiftAddresses, loadWalletCore } from '@/lib/wallet-core';
import { accountWithWallet, FakeAuthenticator, WebApiDouble } from './web-api-double';

const mnemonic = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const otherL1 = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';

beforeAll(async () => {
  await loadWalletCore(await readFile(new URL('../src/gen/wallet-core/wallet_core_bg.wasm', import.meta.url)));
});

async function setup() {
  const server = new WebApiDouble();
  const auth = new FakeAuthenticator();
  const deps: VaultDeps = {
    transport: server.browser().transport,
    passkeys: auth,
    deviceKeys: indexedDbDeviceKeys('bitwindow-web', new IDBFactory()),
    chatKeys: indexedDbChatKeys('bitwindow-web-chat-keys', new IDBFactory()),
  };
  const vault = await accountWithWallet(deps, 'Laptop', { name: 'Main', network: 'signet', mnemonic });
  return { server, auth, deps, vault, view: vault.wallets()[0] };
}

/** The first Coinshift addresses of the test seed. */
function seedAddresses(count: number): Uint8Array[] {
  return coinshiftAddresses(toBinary(WalletSeedSchema, create(WalletSeedSchema, { mnemonic })), 0, count);
}

function fundCoinshift(server: WebApiDouble, address: Uint8Array, sats: bigint, txidByte: number, swapId?: Uint8Array) {
  const txid = new Uint8Array(32).fill(txidByte);
  server.utxos.push(
    create(UtxoSchema, {
      address: { chain: Chain.COINSHIFT, value: address },
      txid,
      vout: 0,
      valueSats: sats,
      height: 50,
      coinshiftOutpoint: { kind: { case: 'regular', value: { txid, vout: 0 } } },
      swapId,
    }),
  );
}

/** An L1 transaction with one input and one OP_RETURN output of `data`. */
function opReturnTx(data: Uint8Array): Uint8Array {
  const script = [0x6a, data.length, ...data];
  return Uint8Array.from([
    ...[2, 0, 0, 0, 1],
    ...new Uint8Array(32).fill(7),
    ...[0, 0, 0, 0, 0, 0xff, 0xff, 0xff, 0xff, 1],
    ...new Uint8Array(8),
    script.length,
    ...script,
    ...[0, 0, 0, 0],
  ]);
}

const sent = (server: WebApiDouble) => JSON.parse(new TextDecoder().decode(server.broadcasts.at(-1)?.raw));

describe('browser Coinshift wallet', () => {
  it('creates, reserves and claims swaps with one prompt each', async () => {
    const { server, auth, vault, view } = await setup();
    view.view.coinshiftAddresses = seedAddresses(20);
    const [first, second] = view.view.coinshiftAddresses;
    fundCoinshift(server, first, 30_000n, 1);
    fundCoinshift(server, second, 60_000n, 2);
    const swapId = new Uint8Array(32).fill(0xab);
    fundCoinshift(server, first, 9_000n, 3, swapId);
    const wallet = await vault.openWallet(view.id);
    try {
      const cs = wallet.coinshift;
      expect(await cs.balance()).toEqual({ confirmedSats: 90_000n, pendingSats: 0n, maturingSats: 0n });
      expect(cs.addresses()[0]).toBe(coinshiftAddressText(first));

      let prompts = auth.prompts;
      const created = await cs.createSwap({
        l1RecipientAddress: otherL1,
        l1AmountSats: 1_000n,
        l2AmountSats: 50_000n,
        requiredConfirmations: 0,
        feeSats: 1_000n,
      });
      expect(auth.prompts).toBe(prompts + 1);
      expect(created.swapId).toMatch(/^[0-9a-f]{64}$/);
      expect(server.broadcasts.at(-1)?.chain).toBe(Chain.COINSHIFT);
      expect(sent(server).transaction.inputs).toHaveLength(1);
      expect(await cs.balance()).toMatchObject({ confirmedSats: 30_000n + 9_000n });

      prompts = auth.prompts;
      const accepted = await cs.acceptSwap('cd'.repeat(32), 1_000n);
      expect(auth.prompts).toBe(prompts + 1);
      expect(cs.addresses()).toContain(accepted.claimerAddress);

      const commitment = cs.paymentCommitment('cd'.repeat(32), accepted.claimerAddress);
      expect(commitment.startsWith(`${toHex(new TextEncoder().encode('CSFT'))}${'cd'.repeat(32)}`)).toBe(true);

      server.swaps = [
        create(SwapSchema, {
          id: swapId,
          state: SwapState.PENDING,
          escrow: [server.utxos[2]],
          reservation: { claimer: first, acceptedAtHeight: 90, expiresAtHeight: 160 },
        }),
      ];
      server.paymentTx = opReturnTx(fromHex(cs.paymentCommitment(toHex(swapId), coinshiftAddressText(first))));
      const l1Txid = `${'12'.repeat(31)}34`;
      prompts = auth.prompts;
      await cs.claimSwap(toHex(swapId), l1Txid, coinshiftAddressText(first));
      expect(auth.prompts).toBe(prompts + 1);
      expect(server.proofReads).toEqual([`34${'12'.repeat(31)}`]);
      expect(server.broadcasts.at(-1)?.chain).toBe(Chain.COINSHIFT);

      server.swaps[0].creator = first;
      prompts = auth.prompts;
      await cs.cancelSwap(toHex(swapId), 1_000n);
      expect(auth.prompts).toBe(prompts + 1);
      expect(sent(server).transaction.outputs[0].content).toMatchObject({ Value: 8_000 });

      await expect(cs.withdraw(otherL1, 1_000_000n, 1_000n, 1_000n)).rejects.toThrow(InsufficientFunds);
    } finally {
      wallet.close();
    }
  });

  it('adds and stores the Coinshift addresses of a wallet on the first receive', async () => {
    const { auth, deps, vault, view } = await setup();
    const addresses = seedAddresses(2);
    expect(view.view.coinshiftAddresses).toEqual([]);
    const wallet = await vault.openWallet(view.id);
    try {
      expect(wallet.coinshift.addresses()).toEqual([]);
      const prompts = auth.prompts;
      expect(await wallet.coinshift.receiveAddress()).toBe(coinshiftAddressText(addresses[0]));
      expect(auth.prompts).toBe(prompts + 1);
      expect(wallet.coinshift.addresses()).toHaveLength(20);
    } finally {
      wallet.close();
    }
    const again = await signIn(deps);
    expect(again.wallets()[0].view.coinshiftAddresses.slice(0, 2)).toEqual(addresses.slice(0, 2));
  });
});

describe('nodeSwaps', () => {
  it('gives the node form, with payment confirmations', () => {
    const claimer = new Uint8Array(20).fill(4);
    const res = create(ListSwapsResponseSchema, {
      coinshiftTip: { height: 120 },
      l1Tip: { height: 1_000 },
      swaps: [
        create(SwapSchema, {
          id: new Uint8Array(32).fill(1),
          state: SwapState.PENDING,
          creator: new Uint8Array(20).fill(2),
          reservation: { claimer, acceptedAtHeight: 100, expiresAtHeight: 172 },
          payment: { txid: Uint8Array.from({ length: 32 }, (_, i) => i), height: 998, claimer },
        }),
        create(SwapSchema, { id: new Uint8Array(32).fill(3), state: SwapState.COMPLETED }),
      ],
    });
    const out = nodeSwaps(res);
    expect(out).toMatchObject({ sidechainHeight: 120, mainchainHeight: 1_000 });
    const [paid, done] = out.swaps;
    expect(paid).toMatchObject({
      id: '01'.repeat(32),
      state: NodeSwapState.PENDING,
      creatorAddress: coinshiftAddressText(new Uint8Array(20).fill(2)),
      recipientAddress: '',
      reservation: { claimerAddress: coinshiftAddressText(claimer), acceptedAtHeight: 100, expiresAtHeight: 172 },
      payment: { claimerAddress: coinshiftAddressText(claimer), confirmations: 3 },
    });
    expect(paid.payment?.txid.slice(0, 4)).toBe('1f1e');
    expect(done.payment).toBeUndefined();
  });
});
