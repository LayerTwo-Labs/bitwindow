// @vitest-environment node

import { readFile } from 'node:fs/promises';
import { create } from '@bufbuild/protobuf';
import { Code, createClient, createRouterTransport } from '@connectrpc/connect';
import { IDBFactory } from 'fake-indexeddb';
import { beforeAll, describe, expect, it } from 'vitest';
import { ExplorerService } from '@/gen/explorer/v1/explorer_pb';
import { MiscService, NewsAction } from '@/gen/misc/v1/misc_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { Chain, UtxoSchema } from '@/gen/web/v1/chain_pb';
import { indexedDbDeviceKeys } from '@/lib/wallet';
import { solveAccountChallenge } from '@/lib/wallet/account-pow-search';
import { browserNodeProcedures, browserNodeTransport } from '@/lib/wallet/browser-node';
import { fromHex, toHex } from '@/lib/wallet/bytes';
import { publicReadClient } from '@/lib/wallet/public-read';
import { PublicSession } from '@/lib/wallet/public-session';
import { publicNodeTransport } from '@/lib/wallet/public-transport';
import { l1Addresses, loadWalletCore } from '@/lib/wallet-core';
import { containsBytes, FakeAuthenticator, WebApiDouble } from './web-api-double';

const mnemonic = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const storyId = '0102030405060708090a0b0c';

beforeAll(async () => {
  await loadWalletCore(await readFile(new URL('../src/gen/wallet-core/wallet_core_bg.wasm', import.meta.url)));
});

/** The server read forward: the chain, and one story of 1000 sats that takes comments of 20 characters. */
function nodeReads() {
  return createRouterTransport(({ service }) => {
    service(OrchestratorService, { getMainchainBlockchainInfo: () => ({ chain: 'signet', blocks: 100 }) });
    service(ExplorerService, { getOverview: () => ({}) });
    service(MiscService, {
      listCoinNews: () => ({ coinNews: [{ itemId: storyId, headline: 'Story', feeSats: 1000n, maxCommentChars: 20 }] }),
    });
  });
}

function fundingTx(script: Uint8Array, sats: bigint, inputByte: number): Uint8Array<ArrayBuffer> {
  const value = new Uint8Array(8);
  new DataView(value.buffer).setBigUint64(0, sats, true);
  return Uint8Array.from([
    ...[2, 0, 0, 0, 1],
    ...new Uint8Array(32).fill(inputByte),
    ...[0, 0, 0, 0, 0, 0xff, 0xff, 0xff, 0xff, 1],
    ...value,
    script.length,
    ...script,
    ...[0, 0, 0, 0],
  ]);
}

async function sha256d(raw: Uint8Array<ArrayBuffer>): Promise<Uint8Array> {
  return new Uint8Array(await crypto.subtle.digest('SHA-256', await crypto.subtle.digest('SHA-256', raw)));
}

async function setup() {
  const server = new WebApiDouble();
  const auth = new FakeAuthenticator();
  const browser = server.browser();
  const store = new Map<string, string>();
  const session = new PublicSession({
      accountPow: solveAccountChallenge,
    vault: { transport: browser.transport, passkeys: auth, deviceKeys: indexedDbDeviceKeys('bitwindow-web', new IDBFactory()) },
    read: publicReadClient(nodeReads()),
    storage: {
      getItem: (key) => store.get(key) ?? null,
      setItem: (key, value) => void store.set(key, value),
      removeItem: (key) => void store.delete(key),
    },
    immediateSignIn: async () => false,
  });
  await session.start();
  await session.createPasskey();
  const transport = publicNodeTransport({ wallet: browserNodeTransport(session), local: browserNodeProcedures, server: nodeReads() });
  const { walletId } = await createClient(WalletManagerService, transport).generateWallet({ name: 'Main', customMnemonic: mnemonic });
  const { vault } = session.open();
  // One coin for each send, as the change of a send is not spendable before its block.
  for (const index of [0, 1, 2]) {
    const [address] = l1Addresses(vault.wallet(walletId).viewBytes, false, index, 1);
    const raw = fundingTx(address.scriptPubkey, 100_000n, index + 1);
    const txid = await sha256d(raw);
    server.rawTransactions.set(toHex(txid), raw);
    server.utxos.push(
      create(UtxoSchema, { address: { chain: Chain.L1, value: address.scriptPubkey }, txid, vout: 0, valueSats: 100_000n, height: 90 }),
    );
  }
  await session.switchWallet(walletId);
  return { server, auth, misc: createClient(MiscService, transport) };
}

const lastRaw = (server: WebApiDouble) => server.broadcasts.at(-1)?.raw ?? new Uint8Array();

describe('coin news in public mode', () => {
  it('broadcasts a story with the bytes of the node after one passkey prompt', async () => {
    const { server, auth, misc } = await setup();
    const prompts = auth.prompts;
    const req = { topic: 'deadbeef', headline: 'Hello CoinNews', content: 'Body text', url: 'https://x.y', subtype: 2, nsfw: true };
    const { txid } = await misc.broadcastNews({ ...req, feeSats: 2000n });
    expect(txid).toMatch(/^[0-9a-f]{64}$/);
    expect(auth.prompts).toBe(prompts + 1);
    expect(server.broadcasts.at(-1)?.chain).toBe(Chain.L1);
    const story = '434e02deadbeef0e48656c6c6f20436f696e4e6577730209426f64792074657874010b68747470733a2f2f782e79050102040101';
    expect(containsBytes(lastRaw(server), fromHex(`6a34${story}`))).toBe(true);

    await misc.broadcastNews({ ...req, headline: 'Rate', feeSatPerVbyte: 40n });
    expect(server.broadcasts).toHaveLength(2);
    const est = await misc.estimateNewsFee({ action: NewsAction.STORY, ...req, body: req.content, headline: 'Rate' });
    expect(est.vsize).toBeGreaterThan(0n);
    await expect(misc.broadcastNews({ ...req, headline: 'x'.repeat(65) })).rejects.toMatchObject({ code: Code.InvalidArgument });
  });

  it('signs a comment with the seed and keeps the rules of its story', async () => {
    const { server, auth, misc } = await setup();
    await expect(misc.commentNews({ parentId: storyId, body: 'Low fee', feeSats: 999n })).rejects.toMatchObject({
      code: Code.InvalidArgument,
    });
    await expect(misc.commentNews({ parentId: storyId, body: 'x'.repeat(21), feeSats: 1000n })).rejects.toThrow('longer than the story');
    await expect(misc.commentNews({ parentId: 'aa'.repeat(12), body: 'Hi', feeSats: 1000n })).rejects.toMatchObject({
      code: Code.FailedPrecondition,
    });
    expect(server.broadcasts).toHaveLength(0);

    const prompts = auth.prompts;
    await misc.commentNews({ parentId: storyId, body: 'Nice post', feeSats: 1000n });
    expect(auth.prompts).toBe(prompts + 1);
    const raw = toHex(lastRaw(server));
    const at = raw.indexOf(`434e03${storyId}`);
    expect(at).toBeGreaterThan(0);
    const signature = raw.slice(at + 30, at + 30 + 192);
    expect(signature).not.toBe('00'.repeat(96));
    expect(raw.slice(at + 30 + 192, at + 30 + 192 + 22)).toBe('02094e69636520706f7374');

    await misc.commentNews({ parentId: 'bb'.repeat(12), rootId: storyId, body: 'Reply', feeSats: 1000n });
    const reply = toHex(lastRaw(server));
    const author = (hex: string, parent: string) => hex.slice(hex.indexOf(`434e03${parent}`) + 30).slice(0, 64);
    expect(author(reply, 'bb'.repeat(12))).toBe(author(raw, storyId));
  });

  it('sends a reaction at its fee and refuses one with no fee', async () => {
    const { server, misc } = await setup();
    await expect(misc.reactNews({ parentId: storyId, emoji: '🔥' })).rejects.toMatchObject({ code: Code.InvalidArgument });
    await misc.reactNews({ parentId: storyId, emoji: '🔥', feeSats: 500n });
    expect(containsBytes(lastRaw(server), fromHex(`434e07${storyId}04f09f94a5`))).toBe(true);
  });

  it('estimates the fee of each action from its size', async () => {
    const { misc } = await setup();
    const story = await misc.estimateNewsFee({ action: NewsAction.STORY, headline: 'Hi', body: 'a'.repeat(300) });
    const reaction = await misc.estimateNewsFee({ action: NewsAction.REACTION, emoji: '🔥' });
    const comment = await misc.estimateNewsFee({ action: NewsAction.COMMENT, body: 'Nice post' });
    expect(story.vsize).toBeGreaterThan(comment.vsize);
    expect(comment.vsize).toBeGreaterThan(reaction.vsize);
    expect(reaction.feeSats).toBeGreaterThan(0n);
    await expect(misc.estimateNewsFee({ action: NewsAction.TOPIC, topicName: 'X' })).rejects.toMatchObject({ code: Code.Unimplemented });
  });
});
