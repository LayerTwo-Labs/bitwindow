// @vitest-environment node

import { readFile } from 'node:fs/promises';
import { create } from '@bufbuild/protobuf';
import { createClient } from '@connectrpc/connect';
import { IDBFactory } from 'fake-indexeddb';
import { beforeAll, describe, expect, it } from 'vitest';
import { BinaryType, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';
import { Chain, UtxoSchema } from '@/gen/web/v1/chain_pb';
import { WatchEventSchema } from '@/gen/web/v1/watch_pb';
import { indexedDbChatKeys, indexedDbDeviceKeys } from '@/lib/wallet';
import { browserNodeProcedures, browserNodeTransport } from '@/lib/wallet/browser-node';
import { autoReveal } from '@/lib/wallet/browser-truthcoin';
import { truthcoinAddressText } from '@/lib/wallet/browser-wallet';
import { fromHex, toHex } from '@/lib/wallet/bytes';
import { publicReadClient } from '@/lib/wallet/public-read';
import { PublicSession } from '@/lib/wallet/public-session';
import { publicNodeTransport } from '@/lib/wallet/public-transport';
import { loadWalletCore } from '@/lib/wallet-core';
import { FakeAuthenticator, WebApiDouble } from './web-api-double';

const mnemonic = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const marketId = 'a41c09e2b7f3';
const decisionId = '80290003';
const ballotKind = 13;

beforeAll(async () => {
  await loadWalletCore(await readFile(new URL('../src/gen/wallet-core/wallet_core_bg.wasm', import.meta.url)));
});

async function setup() {
  const server = new WebApiDouble();
  const auth = new FakeAuthenticator();
  const browser = server.browser();
  const session = new PublicSession({
    vault: { transport: browser.transport, passkeys: auth, deviceKeys: indexedDbDeviceKeys('bitwindow-web', new IDBFactory()), chatKeys: indexedDbChatKeys('bitwindow-web-chat-keys', new IDBFactory()) },
    read: publicReadClient(browser.transport),
  });
  await session.createPasskey();
  await session.addWallet({ name: 'Main', mnemonic });
  const transport = publicNodeTransport({ wallet: browserNodeTransport(session), local: browserNodeProcedures, server: browser.transport });
  const { vault, walletId } = session.open();
  const addresses = vault.wallet(walletId).view.truthcoinAddresses;
  return {
    server,
    auth,
    session,
    addresses,
    truthcoin: createClient(TruthcoinService, transport),
    orchestrator: createClient(OrchestratorService, transport),
  };
}

function fundTruthcoin(server: WebApiDouble, address: Uint8Array, sats: bigint, txidByte: number) {
  const txid = new Uint8Array(32).fill(txidByte);
  server.utxos.push(
    create(UtxoSchema, {
      address: { chain: Chain.TRUTHCOIN, value: address },
      txid,
      vout: 0,
      valueSats: sats,
      height: 50,
      truthcoinOutpoint: { kind: { case: 'regular', value: { txid, vout: 0 } } },
    }),
  );
}

/** Opens the wallet again, so that it reads the server state. */
async function rescan(session: PublicSession) {
  await session.switchWallet(session.open().walletId);
}

const until = async (check: () => Promise<boolean>) => {
  for (let i = 0; i < 200 && !(await check()); i++) {
    await new Promise((r) => setTimeout(r, 5));
  }
  expect(await check()).toBe(true);
};

const signed = (raw: Uint8Array) => JSON.parse(new TextDecoder().decode(raw));
const ballots = (server: WebApiDouble) =>
  [...server.accounts.values()].flatMap((a) => [...a.userData.values()]).filter((d) => d.kind === ballotKind);

describe('browser Truthcoin wallet', () => {
  it('makes the Truthcoin addresses with the seed and keeps the voter address out of receive', async () => {
    const { truthcoin, addresses } = await setup();
    expect(addresses).toHaveLength(1000);
    expect((await truthcoin.getVoterAddress({})).address).toBe(truthcoinAddressText(addresses[0]));
    expect((await truthcoin.getNewAddress({})).address).toBe(truthcoinAddressText(addresses[1]));
    const watched = (await truthcoin.getWalletAddresses({})).addresses;
    expect(watched).toHaveLength(20);
    expect(watched[0]).toBe(truthcoinAddressText(addresses[0]));
  });

  it('reads the balance, quotes a buy and trades at the tip of the wallet state with one prompt', async () => {
    const { server, auth, session, truthcoin, orchestrator, addresses } = await setup();
    fundTruthcoin(server, addresses[1], 100_000n, 1);
    fundTruthcoin(server, addresses[2], 50_000n, 3);
    await rescan(session);
    expect(await orchestrator.getSidechainBalance({ sidechain: BinaryType.TRUTHCOIN })).toMatchObject({ confirmedSats: 150_000n });
    server.truthcoin.markets.set(
      marketId,
      JSON.stringify({
        creator_address: truthcoinAddressText(addresses[1]),
        beta: 1_000_000,
        trading_fee_rate: 0.005,
        outcomes: [
          { outcome_index: 0, price: 0.5 },
          { outcome_index: 1, price: 0.5 },
        ],
        tx_pow_difficulty: 0,
      }),
    );
    const preview = JSON.parse((await truthcoin.marketBuyPreview({ marketId, outcomeIndex: 1, sharesAmount: 1000n })).resultJson);
    expect(preview.cost_sats).toBeGreaterThan(1000);

    const prompts = auth.prompts;
    const result = JSON.parse(
      (await truthcoin.marketBuy({ marketId, outcomeIndex: 1, sharesAmount: 1000, maxCost: 2000n })).resultJson,
    );
    expect(auth.prompts).toBe(prompts + 1);
    const sent = server.broadcasts.at(-1);
    expect(sent?.chain).toBe(Chain.TRUTHCOIN);
    expect(result.txid).toMatch(/^[0-9a-f]{64}$/);
    const trade = signed(sent?.raw ?? new Uint8Array()).transaction.data.Trade;
    expect(trade).toMatchObject({ trader: truthcoinAddressText(addresses[1]), max_cost: 2000 });
    expect(trade.prev_block_hash).toBe(toHex(new Uint8Array(32).fill(Chain.TRUTHCOIN)));
    expect(trade.deltas).toEqual([{ outcome_index: 1, shares: 1000 }]);

    server.truthcoin.blockCount = 111n;
    await expect(truthcoin.marketBuy({ marketId, outcomeIndex: 1, sharesAmount: 10, maxCost: 2000n })).rejects.toThrow(
      '11 blocks old',
    );
  });

  it('shows the least change of an unconfirmed trade as pending, also after a reload, until its block pays it', async () => {
    const { server, session, truthcoin, orchestrator, addresses } = await setup();
    fundTruthcoin(server, addresses[1], 100_000n, 1);
    await rescan(session);
    server.truthcoin.markets.set(
      marketId,
      JSON.stringify({
        beta: 1_000_000,
        trading_fee_rate: 0.005,
        outcomes: [
          { outcome_index: 0, price: 0.5 },
          { outcome_index: 1, price: 0.5 },
        ],
        tx_pow_difficulty: 0,
      }),
    );
    const balance = () => orchestrator.getSidechainBalance({ sidechain: BinaryType.TRUTHCOIN });

    const { txid } = JSON.parse((await truthcoin.marketBuy({ marketId, outcomeIndex: 1, sharesAmount: 1000, maxCost: 2000n })).resultJson);
    expect(await balance()).toMatchObject({ confirmedSats: 0n, pendingSats: 97_000n });
    await expect(truthcoin.marketBuy({ marketId, outcomeIndex: 0, sharesAmount: 1000, maxCost: 2000n })).rejects.toThrow();

    const [funded] = server.utxos;
    funded.spentTxid = fromHex(txid);
    server.utxos.push(
      create(UtxoSchema, {
        address: { chain: Chain.TRUTHCOIN, value: addresses[2] },
        txid: new Uint8Array(32).fill(5),
        valueSats: 5_000n,
        truthcoinOutpoint: { kind: { case: 'regular', value: { txid: new Uint8Array(32).fill(5), vout: 0 } } },
      }),
    );
    const watched = server.watchOpens.at(-1) ?? [];
    server.push(create(WatchEventSchema, { event: { case: 'state', value: server.state(watched) } }));
    await until(async () => (await balance()).pendingSats === 102_000n);
    await rescan(session);
    expect(await balance()).toMatchObject({ confirmedSats: 0n, pendingSats: 102_000n });

    server.utxos.length = 0;
    server.utxos.push(
      create(UtxoSchema, {
        address: { chain: Chain.TRUTHCOIN, value: addresses[1] },
        txid: new Uint8Array(32).fill(9),
        valueSats: 97_400n,
        height: 51,
        truthcoinOutpoint: { kind: { case: 'payout', value: { hash: new Uint8Array(32).fill(9), vout: 0 } } },
      }),
    );
    server.push(create(WatchEventSchema, { event: { case: 'state', value: server.state(server.watchOpens.at(-1) ?? []) } }));
    await until(async () => (await balance()).confirmedSats === 97_400n);
    expect(await balance()).toMatchObject({ confirmedSats: 97_400n, pendingSats: 0n });
  });

  it('writes the ballot salt to the vault before the broadcast, then reveals from the seal change with no prompt', async () => {
    const { server, auth, session, truthcoin, addresses } = await setup();
    fundTruthcoin(server, addresses[1], 100_000n, 2);
    await rescan(session);
    server.truthcoin.periods.set(
      42,
      JSON.stringify({ period_id: 42, status: 'Active', decisions: [{ decision_id_hex: decisionId, header: 'Q', decision_type: 'Binary' }] }),
    );
    let ballotsAtBroadcast = -1;
    const push = server.broadcasts.push.bind(server.broadcasts);
    server.broadcasts.push = (...items) => {
      ballotsAtBroadcast = ballots(server).length;
      return push(...items);
    };

    const prompts = auth.prompts;
    await truthcoin.voteSubmit({ votesJson: JSON.stringify([{ decision_id: decisionId, vote_value: 1 }]) });
    expect(auth.prompts).toBe(prompts + 1);
    expect(ballotsAtBroadcast).toBe(1);
    const seal = signed(server.broadcasts.at(-1)?.raw ?? new Uint8Array()).transaction;
    expect(seal.data.SubmitBallot).toMatchObject({ voter: truthcoinAddressText(addresses[0]), voting_period: 42 });

    expect(await autoReveal(session)).toEqual([]);
    server.truthcoin.slotStatusJson = '{"current_period":43}';
    server.truthcoin.periods.set(42, JSON.stringify({ period_id: 42, status: 'Closed', decisions: [] }));
    const revealed = await autoReveal(session);
    expect(revealed).toHaveLength(1);
    expect(auth.prompts).toBe(prompts + 1);
    const reveal = signed(server.broadcasts.at(-1)?.raw ?? new Uint8Array()).transaction;
    expect(reveal.data.RevealBallot).toMatchObject({ voting_period: 42, votes: [{ vote_value: 1 }] });
    expect(reveal.inputs).toHaveLength(1);
    expect(await autoReveal(session)).toEqual([]);
  });

  it('spends the seal change of a signed reveal last, and drops a reveal that the node refuses', async () => {
    const { server, session, truthcoin, addresses } = await setup();
    fundTruthcoin(server, addresses[1], 100_000n, 2);
    await rescan(session);
    server.truthcoin.periods.set(
      42,
      JSON.stringify({ period_id: 42, status: 'Active', decisions: [{ decision_id_hex: decisionId, header: 'Q', decision_type: 'Binary' }] }),
    );
    const { txid } = await truthcoin.voteSubmit({ votesJson: JSON.stringify([{ decision_id: decisionId, vote_value: 1 }]) });
    const change = signed(server.broadcasts.at(-1)?.raw ?? new Uint8Array()).transaction.outputs[0].content.Value;
    const sealTxid = fromHex(txid);
    server.utxos = [];
    server.utxos.push(
      create(UtxoSchema, {
        address: { chain: Chain.TRUTHCOIN, value: addresses[0] },
        txid: sealTxid,
        vout: 0,
        valueSats: BigInt(change),
        height: 60,
        truthcoinOutpoint: { kind: { case: 'regular', value: { txid: sealTxid, vout: 0 } } },
      }),
    );
    fundTruthcoin(server, addresses[2], 30_000n, 5);
    await rescan(session);

    await truthcoin.transfer({ address: truthcoinAddressText(addresses[3]), amountSats: 10_000n });
    const send = signed(server.broadcasts.at(-1)?.raw ?? new Uint8Array()).transaction;
    expect(send.inputs.map((i: [{ Regular: { txid: string } }]) => i[0].Regular.txid)).toEqual([toHex(new Uint8Array(32).fill(5))]);

    server.truthcoin.slotStatusJson = '{"current_period":43}';
    server.truthcoin.periods.set(42, JSON.stringify({ period_id: 42, status: 'Closed', decisions: [] }));
    server.refuseBroadcast = 'input spent';
    await expect(autoReveal(session)).rejects.toThrow('The reveal failed: the node refused the transaction: input spent');
    expect(await autoReveal(session)).toEqual([]);
  });

  it('seals and sends Votecoin for the sole holder when the call names no actor', async () => {
    const { server, session, truthcoin, addresses } = await setup();
    fundTruthcoin(server, addresses[1], 100_000n, 2);
    await rescan(session);
    const holder = truthcoinAddressText(addresses[2]);
    server.truthcoin.votecoin.set(holder, 500n);
    server.truthcoin.periods.set(
      42,
      JSON.stringify({ period_id: 42, status: 'Active', decisions: [{ decision_id_hex: decisionId, header: 'Q', decision_type: 'Binary' }] }),
    );
    await truthcoin.voteSubmit({ votesJson: JSON.stringify([{ decision_id: decisionId, vote_value: 0 }]) });
    expect(signed(server.broadcasts.at(-1)?.raw ?? new Uint8Array()).transaction.data.SubmitBallot.voter).toBe(holder);
    const [row] = ballots(server);
    expect(row).toBeDefined();
    await expect(truthcoin.voteReveal({ votingPeriod: 42 })).resolves.toMatchObject({ txid: expect.stringMatching(/^[0-9a-f]{64}$/) });
  });

  it('marks the author coin that a beta amplification spends', async () => {
    const { server, session, truthcoin, orchestrator, addresses } = await setup();
    fundTruthcoin(server, addresses[1], 200_000n, 1);
    fundTruthcoin(server, addresses[2], 40_000n, 3);
    await rescan(session);
    server.truthcoin.markets.set(
      marketId,
      JSON.stringify({ creator_address: truthcoinAddressText(addresses[2]), beta: 1_000_000, trading_fee_rate: 0.005, outcomes: [] }),
    );
    await truthcoin.marketAmplifyBeta({ marketId, amountSats: 10_000n });
    const amplify = signed(server.broadcasts.at(-1)?.raw ?? new Uint8Array()).transaction;
    expect(amplify.inputs.map((i: [{ Regular: { txid: string } }]) => i[0].Regular.txid)).toEqual([toHex(new Uint8Array(32).fill(3))]);
    const balance = await orchestrator.getSidechainBalance({ sidechain: BinaryType.TRUTHCOIN });
    expect(balance.confirmedSats).toBe(200_000n);
  });

  it('adds the Truthcoin addresses to a wallet made before them, with one prompt', async () => {
    const { auth, session, addresses } = await setup();
    const { vault, walletId } = session.open();
    vault.wallet(walletId).view.truthcoinAddresses = [];
    const prompts = auth.prompts;
    const added = await vault.addTruthcoinAddresses(walletId);
    expect(auth.prompts).toBe(prompts + 1);
    expect(added.view.truthcoinAddresses.map(toHex)).toEqual(addresses.map(toHex));
    await vault.refresh();
    expect(vault.wallet(walletId).view.truthcoinAddresses).toHaveLength(1000);
  });

  it('refuses a reveal of a ballot that the vault does not hold', async () => {
    const { truthcoin } = await setup();
    await expect(truthcoin.voteReveal({ votingPeriod: 7 })).rejects.toThrow('does not hold the sealed ballot for period 7');
  });
});
