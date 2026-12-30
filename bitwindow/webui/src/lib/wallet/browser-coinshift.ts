import { create, type MessageInitShape } from '@bufbuild/protobuf';
import {
  type ListSwapsResponse as NodeListSwaps,
  ListSwapsResponseSchema as NodeListSwapsSchema,
  type SwapSchema as NodeSwapSchema,
  SwapState as NodeSwapState,
} from '@/gen/coinshift/v1/coinshift_pb';
import type { Utxo } from '@/gen/web/v1/chain_pb';
import { type ListSwapsResponse, type Swap, SwapState } from '@/gen/web/v1/coinshift_pb';
import { toHex } from '@/lib/wallet/bytes';
import type { CoinshiftEscrowUtxo, ThunderOutPoint } from '@/lib/wallet-core';
import { coinshiftDepositAddress } from '@/lib/wallet-core';

/** The base58 form of 20 Coinshift address bytes. */
export function coinshiftAddressText(address: Uint8Array): string {
  return coinshiftDepositAddress(address).split('_')[1];
}

const states: Record<SwapState, NodeSwapState> = {
  [SwapState.UNSPECIFIED]: NodeSwapState.UNSPECIFIED,
  [SwapState.PENDING]: NodeSwapState.PENDING,
  [SwapState.COMPLETED]: NodeSwapState.COMPLETED,
  [SwapState.CANCELLED]: NodeSwapState.CANCELLED,
};

const text = (address: Uint8Array) => (address.length === 0 ? '' : coinshiftAddressText(address));

/** The web API swap list in the form of the node CoinShiftService. */
export function nodeSwaps(res: ListSwapsResponse): NodeListSwaps {
  const l1Tip = res.l1Tip?.height ?? 0;
  return create(NodeListSwapsSchema, {
    sidechainHeight: res.coinshiftTip?.height ?? 0,
    mainchainHeight: l1Tip,
    swaps: res.swaps.map((s) => nodeSwap(s, l1Tip)),
  });
}

function nodeSwap(s: Swap, l1Tip: number): MessageInitShape<typeof NodeSwapSchema> {
  const p = s.payment;
  const payment = p
    ? {
        txid: toHex(p.txid.slice().reverse()),
        claimerAddress: text(p.claimer),
        confirmations: p.height === undefined || l1Tip < p.height ? 0 : l1Tip - p.height + 1,
      }
    : undefined;
  return {
    id: toHex(s.id),
    state: states[s.state],
    l1RecipientAddress: s.l1RecipientAddress,
    l1AmountSats: s.l1AmountSats,
    l2AmountSats: s.l2AmountSats,
    requiredConfirmations: s.requiredConfirmations,
    creatorAddress: text(s.creator),
    recipientAddress: text(s.recipient),
    createdAtHeight: s.createdAtHeight,
    expiresAtHeight: s.expiresAtHeight,
    reservation: s.reservation && {
      claimerAddress: text(s.reservation.claimer),
      acceptedAtHeight: s.reservation.acceptedAtHeight,
      expiresAtHeight: s.reservation.expiresAtHeight,
    },
    payment,
  };
}

/** The Coinshift outpoint of a Coinshift output. */
export function coinshiftOutPoint(utxo: Utxo): ThunderOutPoint {
  const kind = utxo.coinshiftOutpoint?.kind;
  switch (kind?.case) {
    case 'regular':
      return { regular: { txid: kind.value.txid, vout: kind.value.vout } };
    case 'coinbase':
      return { coinbase: { txid: kind.value.txid, vout: kind.value.vout } };
    case 'deposit':
      return { deposit: { txid: kind.value.txid, vout: kind.value.vout } };
    case 'unsuccessfulWithdrawal':
      return { unsuccessfulWithdrawal: { m6id: kind.value.m6id, height: kind.value.height, vout: kind.value.vout } };
    default:
      throw new Error('a Coinshift output has no outpoint');
  }
}

/** The SwapPending outputs of a swap, as a claim spends them. */
export function escrowOf(swap: Swap): CoinshiftEscrowUtxo[] {
  if (swap.escrow.length === 0) {
    throw new Error('the swap has no escrow outputs');
  }
  return swap.escrow.map((u) => ({
    outpoint: coinshiftOutPoint(u),
    address: u.address?.value ?? new Uint8Array(),
    valueSats: u.valueSats,
    swapId: swap.id,
  }));
}
