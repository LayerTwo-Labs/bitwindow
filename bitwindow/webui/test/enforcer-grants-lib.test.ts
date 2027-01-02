// @vitest-environment node

import { readFile } from 'node:fs/promises';
import { create } from '@bufbuild/protobuf';
import { IDBFactory } from 'fake-indexeddb';
import { beforeAll, expect, it } from 'vitest';
import { ListSidechainsResponse_SidechainSchema } from '@/gen/drivechain/v1/drivechain_pb';
import { indexedDbGrants } from '@/lib/connect/grants';
import { errorCode, parseChain } from '@/lib/connect/protocol';
import { type ConnectDeps, handleRequest } from '@/lib/connect/service';
import { vaultSiteAddresses } from '@/lib/connect/site-addresses';
import { indexedDbChatKeys, indexedDbDeviceKeys } from '@/lib/wallet/crypto';
import { loadWalletCore } from '@/lib/wallet-core';
import { accountWithWallet, FakeAuthenticator, WebApiDouble } from './web-api-double';

beforeAll(async () => {
  await loadWalletCore(await readFile(new URL('../src/gen/wallet-core/wallet_core_bg.wasm', import.meta.url)));
});

const ecash = [
  { slot: 8, title: 'Solana' },
  { slot: 9, title: 'Thunder' },
  { slot: 24, title: 'Elements+' },
  { slot: 46, title: 'Flush' },
  { slot: 47, title: 'Shuttle' },
  { slot: 88, title: 'Sidepot' },
  { slot: 98, title: 'zSide' },
  { slot: 130, title: 'FreeBank' },
  { slot: 131, title: 'Tally' },
];

const signet = [
  { slot: 2, title: 'BitNames' },
  { slot: 4, title: 'BitAssets' },
  { slot: 9, title: 'Thunder' },
  { slot: 13, title: 'Truthcoin' },
  { slot: 24, title: 'Elements' },
  { slot: 98, title: 'zSide' },
  { slot: 99, title: 'Photon' },
  { slot: 255, title: 'Coinshift' },
];

const names = (list: typeof ecash) => list.map(({ title }) => title.toLowerCase());

it.each(['ecash', 'signet'] as const)('grants the active chains of the %s enforcer and drops inactive grants', async (network) => {
  const server = new WebApiDouble();
  const active = network === 'ecash' ? ecash : signet;
  server.sidechains = active.map((s) => create(ListSidechainsResponse_SidechainSchema, s));
  const vault = await accountWithWallet(
    {
      transport: server.browser().transport,
      passkeys: new FakeAuthenticator(),
      deviceKeys: indexedDbDeviceKeys('wallet', new IDBFactory()),
      chatKeys: indexedDbChatKeys('chat', new IDBFactory()),
    },
    'Desktop',
    { name: 'Main', network, mnemonic: 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about' },
  );
  const walletId = vault.wallets()[0].id;
  const wallet = await vault.openWallet(walletId);
  const deps: ConnectDeps = {
    origin: 'https://game.example',
    network,
    solana: {
      simulate: () => Promise.reject(new Error('no Solana RPC')),
      send: () => Promise.reject(new Error('no Solana RPC')),
    },
    walletId,
    wallet,
    grants: indexedDbGrants('grants', new IDBFactory()),
    sites: vaultSiteAddresses(vault, walletId),
    ask: async () => true,
  };
  const connect = (chains: string[]) => handleRequest(deps, { method: 'connect', params: { chains } });
  try {
    const grant = await connect(['l1', ...new Set([...names(ecash), ...names(signet)])]);
    if (!('chains' in grant)) {
      throw new Error('the wallet sent no grant');
    }
    expect(grant.network).toBe(network);
    expect([...grant.chains].sort()).toEqual(['l1', ...names(active)].sort());
    expect(() => parseChain('sidepot')).toThrow(expect.objectContaining({ code: errorCode.chainUnsupported }));
    server.sidechains = [];
    expect(await connect(['l1'])).toMatchObject({ chains: ['l1'] });
    await expect(connect(['thunder'])).rejects.toMatchObject({ code: errorCode.chainUnsupported });
  } finally {
    wallet.close();
  }
});
