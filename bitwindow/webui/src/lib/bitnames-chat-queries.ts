'use client';

import { timestampDate } from '@bufbuild/protobuf/wkt';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { type ChatMessage, decodeInbox, depositsToChat, sentToChat } from '@/lib/bitnames-chat';
import { bitnamesFeeSats, bitnamesKey, useBitNamesWallet, type YourNames } from '@/lib/bitnames-queries';
import { usePublicSession } from '@/lib/rpc';
import { fromHex, toHex } from '@/lib/wallet/bytes';
import type { MessageName, OutgoingMessage } from '@/lib/wallet/types';
import { bitnamesVerifyMessage } from '@/lib/wallet-core';

/** A registered name of the wallet. It can send and receive messages. */
export interface Nickname extends MessageName {
  /** Hex of the 20 owner address bytes. */
  owner: string;
  /** Unset when the name has no postage. */
  postage: bigint | undefined;
}

export function nicknamesOf(yours: YourNames | undefined): Nickname[] {
  return (yours?.names ?? []).flatMap((n) =>
    (n.state.kind === 'final' || n.state.kind === 'notFinal') && n.bitname && yours?.owners.has(toHex(n.bitname.owner))
      ? [
          {
            name: n.name ?? n.bitname.plaintextName,
            nameHash: n.nameHash,
            owner: toHex(n.bitname.owner),
            postage: n.bitname.data?.paymailFeeSats,
          },
        ]
      : [],
  );
}

/** The received and sent messages of the wallet. */
export function useInbox(nicknames: Nickname[]) {
  const wallet = useBitNamesWallet();
  const session = usePublicSession();
  return useQuery({
    queryKey: bitnamesKey('inbox', nicknames.map((n) => n.nameHash).join()),
    enabled: wallet !== undefined && nicknames.length > 0,
    queryFn: async (): Promise<ChatMessage[]> => {
      if (!wallet) {
        throw new Error('no wallet is open');
      }
      const [res, confirmed] = await Promise.all([
        session.bitnames.listBitNamesPaymail({ addresses: nicknames.map((n) => fromHex(n.owner)) }),
        wallet.confirmedTxids(),
      ]);
      const paymail = res.paymail.map((p) => ({
        txid: toHex(p.txid),
        vout: p.vout,
        address: toHex(p.address),
        valueSats: p.valueSats,
        memo: p.memo,
        time: p.time ? Math.floor(timestampDate(p.time).getTime() / 1000) : 0,
        deposit: p.deposit,
        depositL1Height: p.depositL1Height,
      }));
      const received = await decodeInbox(
        paymail,
        {
          owners: new Map(nicknames.map((n) => [n.nameHash, n.owner])),
          decrypt: (owner, memo) => wallet.decrypt(owner, memo),
          signer: (key, signature, text) => toHex(bitnamesVerifyMessage({ verifying_key: key, signature }, text)),
          record: async (hash) => (await session.bitnames.getBitName({ nameHash: fromHex(hash) })).bitname,
        },
      );
      const payments = depositsToChat(paymail, new Map(nicknames.map((n) => [n.owner, n.name])), res.l1Tip?.height ?? 0);
      return [...received, ...payments, ...sentToChat(wallet.sentMessages(), confirmed)];
    },
  });
}

/** Signs, encrypts and sends a message. */
export function useSendMessage() {
  const wallet = useBitNamesWallet();
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: (m: Omit<OutgoingMessage, 'feeSats'>) => {
      if (!wallet) {
        throw new Error('the wallet is not connected');
      }
      return wallet.sendMessage({ ...m, feeSats: bitnamesFeeSats });
    },
    onSuccess: () => queryClient.invalidateQueries({ queryKey: bitnamesKey() }),
  });
}
