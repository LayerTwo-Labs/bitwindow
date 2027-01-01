import { create } from '@bufbuild/protobuf';
import { type Client, createClient, type Transport } from '@connectrpc/connect';
import { AddressSchema, Chain, ChainService } from '@/gen/web/v1/chain_pb';
import { type ConnectSite, ConnectSiteSchema } from '@/gen/web/v1/user_data_pb';
import type { WalletView } from '@/gen/web/v1/wallet_data_pb';
import { accountLimit, activePaymentSlots, addressGap, paymentAccount, paymentSidechain } from '@/lib/connect/accounts';
import { maxBatchAddresses } from '@/lib/wallet/address-batches';
import { toHex } from '@/lib/wallet/bytes';
import type { SiteRecord } from '@/lib/wallet/types';
import { connectL1Addresses, connectSidechainAddresses, connectSiteAccount } from '@/lib/wallet-core';

const sidechainIds = { thunder: Chain.THUNDER, bitnames: Chain.BITNAMES, truthcoin: Chain.TRUTHCOIN } as const;

/** The unread addresses of one account on one chain, from position `start`. */
interface Scan {
  site: ConnectSite;
  chain: Chain.L1 | (typeof sidechainIds)[keyof typeof sidechainIds];
  start: number;
}

const countField = (chain: Chain) => (chain === Chain.L1 ? 'l1Count' : 'sidechainCount');

const usedKey = (chain: Chain, value: Uint8Array) => `${chain}:${toHex(value)}`;

// A background tab can delay timers between batches.
function nextTask(): Promise<void> {
  return new Promise((resolve) => {
    const { port1, port2 } = new MessageChannel();
    port1.onmessage = () => {
      port1.close();
      port2.close();
      resolve();
    };
    port2.postMessage(undefined);
  });
}

/**
 * The payment accounts of a seed that have an output, spent or not. An account has one row for each paid
 * sidechain, and only its first row has the L1 count. The server sees only addresses.
 */
export async function recoverSites(
  transport: Transport,
  seed: { view: Uint8Array; walletSeed: Uint8Array },
  accounts = accountLimit,
): Promise<ConnectSite[]> {
  const chain = createClient(ChainService, transport);
  const slots = [...(await activePaymentSlots(transport))];
  const found = Array.from({ length: accounts }, (_, accountNumber) => {
    const account = { origin: paymentAccount(accountNumber), accountNumber };
    return {
      l1: create(ConnectSiteSchema, account),
      sidechains: slots.map(([sidechain, sidechainSlot]) => create(ConnectSiteSchema, { ...account, sidechain, sidechainSlot })),
    };
  });
  const scans: Scan[] = found.flatMap(({ l1, sidechains }) => [
    { site: l1, chain: Chain.L1, start: 0 },
    ...sidechains.map((site) => ({ site, chain: sidechainIds[paymentSidechain(site.sidechain)], start: 0 })),
  ]);
  while (scans.length > 0) {
    scans.push(...(await scanBatch(chain, seed, scans.splice(0, maxBatchAddresses / addressGap))));
  }
  return found.flatMap(({ l1, sidechains }) => {
    const paid = sidechains.filter((s) => s.sidechainCount > 0);
    if (paid.length === 0) {
      return l1.l1Count > 0 ? [l1] : [];
    }
    return paid.map((s, i) => ({ ...s, l1Account: l1.l1Account, l1Count: i === 0 ? l1.l1Count : 0 }));
  });
}

async function scanBatch(
  chain: Client<typeof ChainService>,
  seed: { view: Uint8Array; walletSeed: Uint8Array },
  batch: Scan[],
): Promise<Scan[]> {
  const ranges: (Scan & { values: Uint8Array[] })[] = [];
  for (const scan of batch) {
    await nextTask();
    ranges.push({ ...scan, values: deriveRange(seed, scan) });
  }
  const { state } = await chain.getWalletState({
    addresses: ranges.flatMap((r) => r.values.map((value) => create(AddressSchema, { chain: r.chain, value }))),
  });
  const states = new Map((state?.chains ?? []).map((c) => [c.chain, c]));
  for (const c of new Set(batch.map((s) => s.chain))) {
    if (!states.has(c)) {
      throw new Error(`the server sent no ${Chain[c]} state, so the wallet could not find all payments of this seed`);
    }
  }
  const used = new Set([...states.values()].flatMap((c) => c.usedAddresses.map((a) => usedKey(a.chain, a.value))));
  const more: Scan[] = [];
  for (const { site, chain: c, start, values } of ranges) {
    const last = values.map((value) => used.has(usedKey(c, value))).lastIndexOf(true);
    if (last >= 0) {
      site[countField(c)] = start + last + 1;
      more.push({ site, chain: c, start: start + values.length });
    }
  }
  return more;
}

function deriveRange({ view, walletSeed }: { view: Uint8Array; walletSeed: Uint8Array }, { site, chain, start }: Scan): Uint8Array[] {
  const count = site[countField(chain)] + addressGap - start;
  if (chain !== Chain.L1) {
    if (site.sidechainSlot === undefined) {
      throw new Error(`${site.origin} has no ${site.sidechain} slot`);
    }
    const sidechain = paymentSidechain(site.sidechain);
    const values = connectSidechainAddresses(walletSeed, site.origin, start, count, site.sidechainSlot, sidechain);
    site.sidechainAddresses.push(...values);
    return values;
  }
  site.l1Account ||= connectSiteAccount(view, walletSeed, site.origin);
  return connectL1Addresses(view, site.origin, site.l1Account, start, count).map((a) => a.scriptPubkey);
}

/** The recovered payment accounts of a wallet view, as site records. The records of one account share its L1 count. */
export function recoveredSiteRecords(view: WalletView): SiteRecord[] {
  return view.recoveredSites.map((site) => ({
    origin: site.origin,
    accountNumber: site.accountNumber,
    l1Account: site.l1Account,
    l1Count: Math.max(...view.recoveredSites.filter((s) => s.origin === site.origin).map((s) => s.l1Count)),
    sidechain: site.sidechain === '' ? undefined : paymentSidechain(site.sidechain),
    sidechainSlot: site.sidechainSlot,
    sidechainAddresses: site.sidechainAddresses,
    sidechainCount: site.sidechainCount,
  }));
}
