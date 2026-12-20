'use client';

import type { CallOptions, Transport } from '@connectrpc/connect';
import { createClient } from '@connectrpc/connect';
import { useMemo } from 'react';
import { BbcService } from '@/gen/bbc/v1/bbc_pb';
import { BitAssetsService } from '@/gen/bitassets/v1/bitassets_pb';
import { BitnamesService } from '@/gen/bitnames/v1/bitnames_pb';
import { CoinShiftService } from '@/gen/coinshift/v1/coinshift_pb';
import { PhotonService } from '@/gen/photon/v1/photon_pb';
import { SidepotService } from '@/gen/sidepot/v1/sidepot_pb';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';
import { ZSideService } from '@/gen/zside/v1/zside_pb';
import { useDrivechaindTransport } from '@/lib/rpc';
import { sideFeeSats } from '@/lib/sidechains';

/** One wallet transaction of a sidechain node. A zero height or time is unknown. */
export type ChainWalletTx = {
  txid: string;
  valueSats: bigint;
  feeSats: bigint;
  blockHeight: number;
  blockTime: bigint;
  confirmed: boolean;
};

export type WithdrawFee = { kind: 'fixed'; sats: bigint } | { kind: 'rate'; satPerByte: number; reserveSats: bigint };

/** The calls the web makes on the node of one sidechain. */
export type ChainApi = {
  newAddress: (options: CallOptions) => Promise<string>;
  withdraw?: (
    request: { address: string; amountSats: bigint; mainFeeSats: bigint },
    options: CallOptions,
  ) => Promise<string>;
  transfer?: (request: { address: string; amountSats: bigint }, options: CallOptions) => Promise<string>;
  withdrawFee: WithdrawFee;
  pendingBundleJson?: () => Promise<string>;
  walletUtxosJson?: () => Promise<string>;
  walletStxosJson?: () => Promise<string>;
  walletTransactions?: () => Promise<{ transactions: ChainWalletTx[]; tipHeight: number }>;
};

const fixedSideFee: WithdrawFee = { kind: 'fixed', sats: sideFeeSats };

function thunderFamily(
  service:
    | typeof ThunderService
    | typeof BitnamesService
    | typeof BitAssetsService
    | typeof PhotonService
    | typeof CoinShiftService
    | typeof SidepotService,
  transport: Transport,
): ChainApi {
  const client = createClient(service as typeof ThunderService, transport);
  const api: ChainApi = {
    newAddress: async (options) => (await client.getNewAddress({}, options)).address,
    withdraw: async ({ address, amountSats, mainFeeSats }, options) =>
      (
        await client.withdraw(
          { address, amountSats, sideFeeSats, mainFeeSats },
          options,
        )
      ).txid,
    withdrawFee: fixedSideFee,
    pendingBundleJson: async () => (await client.getPendingWithdrawalBundle({})).bundleJson,
    walletUtxosJson: async () => (await client.getWalletUtxos({})).utxosJson,
    walletStxosJson: async () => (await client.getWalletStxos({})).stxosJson,
  };
  if (service === ThunderService) {
    api.walletTransactions = async () => {
      const res = await client.listWalletTransactions({});
      return { transactions: res.transactions, tipHeight: res.tipHeight };
    };
  }
  return api;
}

/** The node calls of the sidechain binary name on a transport, or null when the web has no client for it. */
export function buildChainApi(name: string, transport: Transport): ChainApi | null {
  switch (name) {
    case 'thunder':
      return thunderFamily(ThunderService, transport);
    case 'bitnames':
      return thunderFamily(BitnamesService, transport);
    case 'bitassets':
      return thunderFamily(BitAssetsService, transport);
    case 'photon':
      return thunderFamily(PhotonService, transport);
    case 'coinshift':
      return thunderFamily(CoinShiftService, transport);
    case 'sidepot':
      return thunderFamily(SidepotService, transport);
    case 'truthcoin': {
      const client = createClient(TruthcoinService, transport);
      return {
        newAddress: async (options) => (await client.getNewAddress({}, options)).address,
        withdraw: async ({ address, amountSats, mainFeeSats }, options) =>
          (await client.withdraw({ address, amountSats, mainFeeSats }, options)).txid,
        transfer: async ({ address, amountSats }, options) => (await client.transfer({ address, amountSats }, options)).txid,
        withdrawFee: { kind: 'rate', satPerByte: 1, reserveSats: 1000n },
        pendingBundleJson: async () => (await client.getPendingWithdrawalBundle({})).bundleJson,
        walletUtxosJson: async () => (await client.getWalletUtxos({})).utxosJson,
        walletStxosJson: async () => (await client.getWalletStxos({})).stxosJson,
      };
    }
    case 'zside': {
      const client = createClient(ZSideService, transport);
      return {
        newAddress: async (options) => (await client.getNewTransparentAddress({}, options)).address,
        withdraw: async ({ address, amountSats, mainFeeSats }, options) =>
          (await client.withdraw({ address, amountSats, sideFeeSats, mainFeeSats }, options)).txid,
        withdrawFee: fixedSideFee,
        pendingBundleJson: async () => (await client.getPendingWithdrawalBundle({})).bundleJson,
        walletUtxosJson: async () => (await client.getWalletUtxos({})).utxosJson,
        walletStxosJson: async () => (await client.getWalletStxos({})).stxosJson,
        walletTransactions: async () => ({
          transactions: (await client.listWalletTransactions({})).transactions.map((tx) => ({
            txid: tx.txid,
            valueSats: tx.valueSats,
            feeSats: 0n,
            blockHeight: 0,
            blockTime: 0n,
            confirmed: tx.confirmed,
          })),
          tipHeight: 0,
        }),
      };
    }
    case 'bbc': {
      const client = createClient(BbcService, transport);
      return {
        newAddress: async (options) => (await client.getNewAddress({}, options)).address,
        withdrawFee: fixedSideFee,
      };
    }
    default:
      return null;
  }
}

/** The node calls of the sidechain binary name, or null when the web has no client for it. */
export function useChainApi(name: string): ChainApi | null {
  const transport = useDrivechaindTransport();
  return useMemo(() => buildChainApi(name, transport), [name, transport]);
}
