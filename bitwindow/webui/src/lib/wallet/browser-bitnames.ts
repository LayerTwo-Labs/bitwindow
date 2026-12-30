import { create } from '@bufbuild/protobuf';
import { timestampDate, timestampFromDate } from '@bufbuild/protobuf/wkt';
import type { Utxo } from '@/gen/web/v1/chain_pb';
import {
  type BitNameClaim,
  BitNameClaimSchema,
  BitNamesMessageSchema,
  type UserDataItem,
  UserDataItemSchema,
} from '@/gen/web/v1/user_data_pb';
import type { Claim } from '@/lib/bitnames';
import { fromHex, toHex } from '@/lib/wallet/bytes';
import type { ClaimStore, SentMessage, SentStore } from '@/lib/wallet/types';
import { bitnamesDepositAddress, type ThunderOutPoint } from '@/lib/wallet-core';

/** The base58 form of 20 BitNames address bytes. */
export function bitnamesAddressText(address: Uint8Array): string {
  return bitnamesDepositAddress(address).split('_')[1];
}

export function bitnamesOutPoint(utxo: Utxo): ThunderOutPoint {
  const kind = utxo.bitnamesOutpoint?.kind;
  switch (kind?.case) {
    case 'regular':
      return { regular: { txid: kind.value.txid, vout: kind.value.vout } };
    case 'coinbase':
      return { coinbase: { txid: kind.value.txid, vout: kind.value.vout } };
    case 'deposit':
      return { deposit: { txid: kind.value.txid, vout: kind.value.vout } };
    case 'unsuccessfulWithdrawal':
      return {
        unsuccessfulWithdrawal: { m6id: kind.value.m6id, height: kind.value.height, vout: kind.value.vout },
      };
    default:
      throw new Error('a BitNames output has no outpoint');
  }
}

export function claimFromProto(c: BitNameClaim): Claim {
  return {
    name: c.name,
    keyIndex: c.keyIndex,
    reservationTxid: toHex(c.reservationTxid),
    registrationTxid: toHex(c.registrationTxid),
    registrationTx: c.registrationTx,
    feeSats: c.feeSats,
    reservedAt: c.reservedAt ? Math.floor(timestampDate(c.reservedAt).getTime() / 1000) : 0,
  };
}

export function claimItem(claim: Claim): UserDataItem {
  return create(UserDataItemSchema, {
    item: {
      case: 'bitnameClaim',
      value: create(BitNameClaimSchema, {
        name: claim.name,
        keyIndex: claim.keyIndex,
        reservationTxid: fromHex(claim.reservationTxid),
        registrationTxid: fromHex(claim.registrationTxid),
        registrationTx: claim.registrationTx,
        feeSats: claim.feeSats,
        reservedAt: timestampFromDate(new Date(claim.reservedAt * 1000)),
      }),
    },
  });
}

/** The vault user data that a claim store reads and writes. */
export interface ClaimUserData {
  userData(walletId: string): { id: string; item: UserDataItem }[];
  putUserData(item: UserDataItem, options: { walletId: string }): Promise<string>;
  deleteUserData(id: string): Promise<void>;
}

/** The claims of wallet `walletId` in the vault user data. */
export function vaultClaims(vault: ClaimUserData, walletId: string): ClaimStore {
  const rows = () =>
    vault.userData(walletId).flatMap(({ id, item: { item } }) => (item.case === 'bitnameClaim' ? [{ id, claim: claimFromProto(item.value) }] : []));
  return {
    list: () => rows().map((r) => r.claim),
    put: async (claim) => {
      await vault.putUserData(claimItem(claim), { walletId });
    },
    remove: async (reservationTxid) => {
      for (const r of rows().filter((r) => r.claim.reservationTxid === reservationTxid)) {
        await vault.deleteUserData(r.id);
      }
    },
  };
}

export function sentItem(m: SentMessage): UserDataItem {
  return create(UserDataItemSchema, {
    item: {
      case: 'bitnamesMessage',
      value: create(BitNamesMessageSchema, {
        txid: fromHex(m.txid),
        recipient: m.recipient,
        text: m.text,
        amountSats: m.amountSats,
        sentAt: timestampFromDate(new Date(m.sentAt * 1000)),
      }),
    },
  });
}

/** The sent messages of wallet `walletId` in the vault user data. */
export function vaultSent(vault: ClaimUserData, walletId: string): SentStore {
  return {
    list: () =>
      vault.userData(walletId).flatMap(({ item: { item } }) =>
        item.case === 'bitnamesMessage'
          ? [
              {
                txid: toHex(item.value.txid),
                recipient: item.value.recipient,
                text: item.value.text,
                amountSats: item.value.amountSats,
                sentAt: item.value.sentAt ? Math.floor(timestampDate(item.value.sentAt).getTime() / 1000) : 0,
              },
            ]
          : [],
      ),
    put: async (m) => {
      await vault.putUserData(sentItem(m), { walletId });
    },
  };
}
