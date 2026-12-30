'use client';

import { skipToken, useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { useEffect, useRef, useState, useSyncExternalStore } from 'react';
import type { BitName, BitNameRegistration } from '@/gen/web/v1/bitnames_pb';
import { type Claim, type ClaimState, claimState, fallbackDue, type NameRecord, type Tips } from '@/lib/bitnames';
import { keys } from '@/lib/queries';
import { usePublicSession } from '@/lib/rpc';
import { sideFeeSats } from '@/lib/sidechains';
import { fromHex, toHex } from '@/lib/wallet/bytes';
import type { BitNamesWallet, NameDataChange } from '@/lib/wallet/types';
import { bitnamesNameHash } from '@/lib/wallet-core';

/** The query key of a BitNames read. A wallet change refreshes every one. */
export const bitnamesKey = (...rest: unknown[]) => [...keys.chain('bitnames'), ...rest];

/** The fee of each BitNames transaction. */
export const bitnamesFeeSats = sideFeeSats;

/** The postage a new name sets. */
export const DEFAULT_POSTAGE_SATS = 1000n;

/** The BitNames part of the open browser wallet, or undefined while none is open. */
export function useBitNamesWallet(): BitNamesWallet | undefined {
  const session = usePublicSession();
  const state = useSyncExternalStore(session.subscribe, session.snapshot, session.snapshot);
  return state.status === 'open' ? state.wallet.bitnames : undefined;
}

export function nameHashHex(name: string): string {
  return toHex(bitnamesNameHash(name));
}

export function recordOf(bitname: BitName | undefined): NameRecord | undefined {
  return bitname?.owner.length
    ? { owner: toHex(bitname.owner), registeredHeight: bitname.registeredHeight, reservationL1Height: bitname.reservationL1Height }
    : undefined;
}

/** One name of the wallet: a claim, a name output, or both. */
export interface YourName {
  nameHash: string;
  /** Null for a name with no claim in this vault. */
  name: string | null;
  claim: Claim | null;
  registration: BitNameRegistration | undefined;
  bitname: BitName | undefined;
  state: ClaimState;
}

export interface YourNames {
  names: YourName[];
  tips: Tips;
  owners: ReadonlySet<string>;
}

/** The claims and the names of the wallet, with their state on the chain. */
export function useYourNames() {
  const wallet = useBitNamesWallet();
  const session = usePublicSession();
  return useQuery({
    queryKey: bitnamesKey('yours'),
    enabled: wallet !== undefined,
    queryFn: async (): Promise<YourNames> => {
      if (!wallet) {
        throw new Error('no wallet is open');
      }
      const claims = wallet.claims();
      const owners = wallet.ownerHexes();
      const byHash = new Map<string, Claim>(claims.map((c) => [nameHashHex(c.name), c]));
      const hashes = [...new Set([...byHash.keys(), ...wallet.names().map((n) => n.nameHash)])];
      const [regs, records] = await Promise.all([
        claims.length > 0
          ? session.bitnames.getBitNameRegistrations({ reservationTxids: claims.map((c) => fromHex(c.reservationTxid)) })
          : undefined,
        Promise.all(hashes.map((h) => session.bitnames.getBitName({ nameHash: fromHex(h) }))),
      ]);
      const tipSource = regs ?? records[0];
      const tips: Tips = { bitnames: tipSource?.bitnamesTip?.height ?? 0, l1: tipSource?.l1Tip?.height ?? 0 };
      const regOf = new Map((regs?.registrations ?? []).map((r) => [toHex(r.reservationTxid), r]));
      const names = hashes.map((nameHash, i): YourName => {
        const claim = byHash.get(nameHash) ?? null;
        const registration = claim ? regOf.get(claim.reservationTxid) : undefined;
        const bitname = records[i].bitname;
        return { nameHash, name: claim?.name ?? null, claim, registration, bitname, state: claimState(registration, recordOf(bitname), owners, tips) };
      });
      return { names, tips, owners };
    },
  });
}

/** Sends the registration copy of each claim that the server did not send, and frees the change of each lost claim. */
export function useClaimKeeper(yours: YourNames | undefined): string | null {
  const wallet = useBitNamesWallet();
  const queryClient = useQueryClient();
  const sent = useRef(new Set<string>());
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    if (!wallet || !yours) {
      return;
    }
    for (const n of yours.names) {
      const claim = n.claim;
      if (!claim) {
        continue;
      }
      if (n.state.kind === 'lost') {
        wallet.release(claim.reservationTxid);
        continue;
      }
      if (fallbackDue(n.registration, yours.tips) && !sent.current.has(claim.reservationTxid)) {
        sent.current.add(claim.reservationTxid);
        wallet.sendRegistration(claim).then(
          () => void queryClient.invalidateQueries({ queryKey: bitnamesKey() }),
          (err: unknown) => {
            sent.current.delete(claim.reservationTxid);
            setError(err instanceof Error ? err.message : String(err));
          },
        );
      }
    }
  }, [wallet, yours, queryClient]);
  return error;
}

/** The chain record of one name hash. Disabled for an empty hash. */
export function useBitName(nameHash: string) {
  const session = usePublicSession();
  return useQuery({
    queryKey: bitnamesKey('name', nameHash),
    enabled: nameHash !== '',
    queryFn: () => session.bitnames.getBitName({ nameHash: fromHex(nameHash) }),
  });
}

/** The BitNames balance of the browser wallet. Maturing holds deposits that BitNames does not let spend yet. */
export function useBitNamesBalance() {
  const wallet = useBitNamesWallet();
  return useQuery({ queryKey: bitnamesKey('walletBalance'), queryFn: wallet ? () => wallet.balance() : skipToken });
}

export function useBitNamesStats() {
  const session = usePublicSession();
  return useQuery({ queryKey: bitnamesKey('stats'), queryFn: () => session.bitnames.getBitNamesStats({}) });
}

const listLimit = 20;

export function useAllBitNames() {
  const session = usePublicSession();
  return useQuery({ queryKey: bitnamesKey('all'), queryFn: () => session.bitnames.listBitNames({ limit: listLimit }) });
}

const blockLimit = 50;

export function useBitNamesBlocks() {
  const session = usePublicSession();
  return useQuery({ queryKey: bitnamesKey('blocks'), queryFn: () => session.bitnames.listBitNamesBlocks({ limit: blockLimit }) });
}

function useRefresh() {
  const queryClient = useQueryClient();
  return () => queryClient.invalidateQueries({ queryKey: bitnamesKey() });
}

/** Signs and sends a claim of a name that sets postage `postageSats`, or none when unset. Gives the claim. */
export function useClaimName() {
  const wallet = useBitNamesWallet();
  const refresh = useRefresh();
  return useMutation({
    mutationFn: ({ name, postageSats }: { name: string; postageSats: bigint | undefined }) => {
      if (!wallet) {
        throw new Error('the wallet is not connected');
      }
      return wallet.claim(name, bitnamesFeeSats, postageSats);
    },
    onSuccess: refresh,
  });
}

/** Changes the data of a name of the wallet. Gives the txid. */
export function useUpdateName() {
  const wallet = useBitNamesWallet();
  const refresh = useRefresh();
  return useMutation({
    mutationFn: ({ nameHash, data }: { nameHash: string; data: NameDataChange }) => {
      if (!wallet) {
        throw new Error('the wallet is not connected');
      }
      return wallet.update(nameHash, data, bitnamesFeeSats);
    },
    onSuccess: refresh,
  });
}
