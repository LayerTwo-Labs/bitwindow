'use client';

import type { Transport } from '@connectrpc/connect';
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
import { publicMode } from '@/lib/mode';
import { useDrivechaindTransport } from '@/lib/rpc';
import { sidechainConfirmations, sideFeeSats } from '@/lib/sidechains';

/** One wallet transaction of a sidechain node. A zero height or time is unknown. */
export type ChainWalletTx = {
  txid: string;
  valueSats: bigint;
  feeSats: bigint;
  blockHeight: number;
  blockTime: bigint;
  confirmed: boolean;
  /** 0 in the mempool. Null when the block or the tip is not known. */
  confirmations: number | null;
};

export type WithdrawFee = { kind: 'fixed'; sats: bigint } | { kind: 'rate'; satPerByte: number; reserveSats: bigint };

/** The calls the web makes on the node of one sidechain. */
export type ChainApi = {
  newAddress: () => Promise<string>;
  withdraw?: (request: { address: string; amountSats: bigint; mainFeeSats: bigint }) => Promise<string>;
  transfer?: (request: { address: string; amountSats: bigint }) => Promise<string>;
  withdrawFee: WithdrawFee;
  pendingBundleJson?: () => Promise<string>;
  walletUtxosJson?: () => Promise<string>;
  walletStxosJson?: () => Promise<string>;
  walletTransactions?: () => Promise<ChainWalletTx[]>;
  /** The JSON result of a raw RPC call to the node. */
  callRaw?: (method: string, paramsJson: string) => Promise<string>;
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
    newAddress: async () => (await client.getNewAddress({})).address,
    withdraw: async ({ address, amountSats, mainFeeSats }) =>
      (
        await client.withdraw(
          { address, amountSats, sideFeeSats, mainFeeSats },
        )
      ).txid,
    withdrawFee: fixedSideFee,
    pendingBundleJson: async () => (await client.getPendingWithdrawalBundle({})).bundleJson,
    walletUtxosJson: async () => (await client.getWalletUtxos({})).utxosJson,
    walletStxosJson: async () => (await client.getWalletStxos({})).stxosJson,
    ...(publicMode ? {} : { callRaw: async (method: string, paramsJson: string) => (await client.callRaw({ method, paramsJson })).resultJson }),
  };
  if (service === ThunderService) {
    api.walletTransactions = async () => {
      const res = await client.listWalletTransactions({});
      return res.transactions.map((tx) => ({
        txid: tx.txid,
        valueSats: tx.valueSats,
        feeSats: tx.feeSats,
        blockHeight: tx.blockHeight,
        blockTime: tx.blockTime,
        confirmed: tx.confirmed,
        confirmations: sidechainConfirmations(tx, res.tipHeight) ?? null,
      }));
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
        newAddress: async () => (await client.getNewAddress({})).address,
        withdraw: async ({ address, amountSats, mainFeeSats }) =>
          (await client.withdraw({ address, amountSats, mainFeeSats })).txid,
        transfer: async ({ address, amountSats }) => (await client.transfer({ address, amountSats })).txid,
        withdrawFee: { kind: 'rate', satPerByte: 1, reserveSats: 1000n },
        pendingBundleJson: async () => (await client.getPendingWithdrawalBundle({})).bundleJson,
        walletUtxosJson: async () => (await client.getWalletUtxos({})).utxosJson,
        walletStxosJson: async () => (await client.getWalletStxos({})).stxosJson,
        callRaw: async (method, paramsJson) => (await client.callRaw({ method, paramsJson })).resultJson,
      };
    }
    case 'zside': {
      const client = createClient(ZSideService, transport);
      return {
        newAddress: async () => (await client.getNewTransparentAddress({})).address,
        withdraw: async ({ address, amountSats, mainFeeSats }) =>
          (await client.withdraw({ address, amountSats, sideFeeSats, mainFeeSats })).txid,
        withdrawFee: fixedSideFee,
        pendingBundleJson: async () => (await client.getPendingWithdrawalBundle({})).bundleJson,
        walletUtxosJson: async () => (await client.getWalletUtxos({})).utxosJson,
        walletStxosJson: async () => (await client.getWalletStxos({})).stxosJson,
        walletTransactions: async () =>
          (await client.listWalletTransactions({})).transactions.map((tx) => ({
            txid: tx.txid,
            valueSats: tx.valueSats,
            feeSats: 0n,
            blockHeight: 0,
            blockTime: 0n,
            confirmed: tx.confirmed,
            confirmations: tx.confirmed ? null : 0,
          })),
        callRaw: async (method, paramsJson) => (await client.callRaw({ method, paramsJson })).resultJson,
      };
    }
    case 'bbc': {
      const client = createClient(BbcService, transport);
      return {
        newAddress: async () => (await client.getNewAddress({})).address,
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
