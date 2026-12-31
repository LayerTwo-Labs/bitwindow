// @vitest-environment node

import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { create } from '@bufbuild/protobuf';
import { createClient } from '@connectrpc/connect';
import { IDBFactory } from 'fake-indexeddb';
import { beforeAll, describe, expect, it } from 'vitest';
import { BinaryType, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';
import { Chain, UtxoSchema } from '@/gen/web/v1/chain_pb';
import { buyLimitSats } from '@/lib/truthcoin';
import { indexedDbChatKeys, indexedDbDeviceKeys } from '@/lib/wallet';
import { solveAccountChallenge } from '@/lib/wallet/account-pow-search';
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
      accountPow: solveAccountChallenge,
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

const binaryMarket = JSON.stringify({
  beta: 1_000_000,
  trading_fee_rate: 0.005,
  outcomes: [
    { outcome_index: 0, price: 0.5 },
    { outcome_index: 1, price: 0.5 },
  ],
  tx_pow_difficulty: 0,
});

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

  it('places bet after bet from one coin before a block, each from the change of the split before it', async () => {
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
    const regular = (input: [{ Regular: { txid: string; vout: number } }, string]) => input[0].Regular;
    const value = (tx: { outputs: { address: string; content: { Value: number } }[] }, vout: number) => BigInt(tx.outputs[vout].content.Value);

    for (let bet = 0; bet < 3; bet++) {
      await truthcoin.marketBuy({ marketId, outcomeIndex: bet % 2, sharesAmount: 1000, maxCost: 2000n });
    }
    const raws = server.broadcasts.slice(-6).map((b) => b.raw);
    const sent = raws.map((raw) => signed(raw).transaction);
    const txidOf = (raw: Uint8Array) => createHash('sha256').update(raw).digest('hex');
    const splitTxids = [raws[0], raws[2], raws[4]].map(txidOf);
    const tradeTxids = [raws[1], raws[3], raws[5]].map(txidOf);
    const splits = [sent[0], sent[2], sent[4]];
    const trades = [sent[1], sent[3], sent[5]];
    for (const [i, trade] of trades.entries()) {
      expect(trade.outputs).toEqual([]);
      expect(trade.inputs).toHaveLength(1);
      expect(regular(trade.inputs[0]).vout).toBe(0);
      expect(value(splits[i], 0)).toBeGreaterThanOrEqual(2000n + 1000n);
      if (i > 0) {
        expect(splits[i].inputs).toHaveLength(1);
        expect(regular(splits[i].inputs[0])).toEqual({ txid: splitTxids[i - 1], vout: 1 });
      }
    }
    const change = value(splits[2], 1);
    expect(await balance()).toMatchObject({ confirmedSats: change, pendingSats: 0n });

    const coin = (address: Uint8Array, txid: string, vout: number, sats: bigint, spentBy?: string) =>
      create(UtxoSchema, {
        address: { chain: Chain.TRUTHCOIN, value: address },
        txid: fromHex(txid),
        vout,
        valueSats: sats,
        spentTxid: spentBy === undefined ? undefined : fromHex(spentBy),
        truthcoinOutpoint: { kind: { case: 'regular', value: { txid: fromHex(txid), vout } } },
      });
    const [funded] = server.utxos;
    funded.spentTxid = fromHex(splitTxids[0]);
    const bytesOf = (text: string) => addresses.find((a) => truthcoinAddressText(a) === text) ?? new Uint8Array();
    for (const [i, split] of splits.entries()) {
      server.utxos.push(coin(bytesOf(split.outputs[0].address), splitTxids[i], 0, value(split, 0), tradeTxids[i]));
      server.utxos.push(coin(bytesOf(split.outputs[1].address), splitTxids[i], 1, value(split, 1), splitTxids[i + 1]));
    }
    await rescan(session);
    expect(await balance()).toMatchObject({ confirmedSats: change, pendingSats: 0n });
  });

  it('quotes the miner fees of the split and the trade that a buy signs', async () => {
    const { server, session, truthcoin, addresses } = await setup();
    fundTruthcoin(server, addresses[1], 100_000n, 1);
    await rescan(session);
    server.truthcoin.markets.set(marketId, binaryMarket);
    const preview = JSON.parse((await truthcoin.marketBuyPreview({ marketId, outcomeIndex: 1, sharesAmount: 1000n })).resultJson);
    const maxCost = BigInt(buyLimitSats(preview.cost_sats));
    await truthcoin.marketBuy({ marketId, outcomeIndex: 1, sharesAmount: 1000, maxCost });
    const [split] = server.broadcasts.slice(-2).map((b) => signed(b.raw).transaction);
    const [paid, change] = split.outputs.map((o: { content: { Value: number } }) => BigInt(o.content.Value));
    const tradeFee = paid - maxCost;
    expect(BigInt(preview.miner_fee_sats)).toBe(tradeFee + 100_000n - paid - change);
    expect(BigInt(preview.miner_fee_sats)).toBeGreaterThan(tradeFee);
  });

  it('counts the change of a sell that spends the change of a local buy as pending', async () => {
    const { server, session, truthcoin, orchestrator, addresses } = await setup();
    fundTruthcoin(server, addresses[1], 100_000n, 1);
    await rescan(session);
    server.truthcoin.markets.set(marketId, binaryMarket);
    await truthcoin.marketBuy({ marketId, outcomeIndex: 1, sharesAmount: 1000, maxCost: 2000n });
    const change = BigInt(signed(server.broadcasts.at(-2)?.raw ?? new Uint8Array()).transaction.outputs[1].content.Value);
    await truthcoin.marketSell({ marketId, outcomeIndex: 1, sharesAmount: 500n, minProceeds: 100n, sellerAddress: truthcoinAddressText(addresses[1]) });
    const sell = signed(server.broadcasts.at(-1)?.raw ?? new Uint8Array()).transaction;
    expect(sell.inputs).toHaveLength(1);
    const balance = await orchestrator.getSidechainBalance({ sidechain: BinaryType.TRUTHCOIN });
    expect(balance.confirmedSats).toBe(0n);
    expect(balance.pendingSats).toBeGreaterThan(change - 2000n);
    expect(balance.pendingSats).toBeLessThanOrEqual(change + 100n);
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
    fundTruthcoin(server, addresses[2], 300_000n, 5);
    await rescan(session);

    await truthcoin.transfer({ address: truthcoinAddressText(addresses[3]), amountSats: 10_000n });
    const send = signed(server.broadcasts.at(-1)?.raw ?? new Uint8Array()).transaction;
    expect(send.inputs.map((i: [{ Regular: { txid: string } }]) => i[0].Regular.txid)).toEqual([toHex(new Uint8Array(32).fill(5))]);

    server.truthcoin.markets.set(marketId, binaryMarket);
    await truthcoin.marketBuy({ marketId, outcomeIndex: 1, sharesAmount: 1000, maxCost: BigInt(change) - 1000n });
    const buy = signed(server.broadcasts.at(-1)?.raw ?? new Uint8Array()).transaction;
    expect(buy.inputs.map((i: [{ Regular: { txid: string } }]) => i[0].Regular.txid)).not.toContain(txid);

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
