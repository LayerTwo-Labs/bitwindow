import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useCallback, useSyncExternalStore } from 'react';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useCurrentNetworkRow } from '@/lib/core-network';
import { publicMode } from '@/lib/mode';
import { notifications } from '@/lib/notifications';
import { useNetwork, useSlots, useWallets } from '@/lib/queries';
import { useClient, usePublicSession } from '@/lib/rpc';
import { railFilter } from '@/lib/sidechains';
import { solanaShown } from '@/lib/solana';

const balanceMs = 10_000;

/** The Solana row of the open wallet: the balance in sats, undefined while unknown, and the tap. */
export type SolanaRow = { balanceSats: bigint | undefined; open: () => void };

/** True when the open browser wallet has its Solana address. */
function usePublicSolanaAddress(): boolean {
  const session = usePublicSession();
  return useSyncExternalStore(
    session.subscribe,
    () => {
      const state = session.snapshot();
      return state.status === 'open' && state.wallet.solanaAddress() !== undefined;
    },
    () => false,
  );
}

/** Asks the passkey and adds the Solana address to the open browser wallet. */
function usePublicAddSolanaAddress(): () => Promise<void> {
  const session = usePublicSession();
  return useCallback(() => session.open().wallet.addSolanaAddress(), [session]);
}

const useSolanaAddress: () => boolean = publicMode ? usePublicSolanaAddress : () => true;

const useAddSolanaAddress: () => (() => Promise<void>) | null = publicMode ? usePublicAddSolanaAddress : () => null;

/** The Solana row, or null where it does not show. */
export function useSolanaRow(): SolanaRow | null {
  const network = useNetwork();
  const slots = useSlots().data;
  const wallets = useWallets().data;
  const siteUrl = useCurrentNetworkRow().data?.solanaSiteUrl ?? '';
  const manager = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const hasAddress = useSolanaAddress();
  const addAddress = useAddSolanaAddress();
  const active = wallets?.wallets.find((w) => w.id === wallets.activeWalletId);
  const shown =
    active !== undefined &&
    solanaShown({
      networkId: network.id,
      activeSlots: railFilter(network.id, slots),
      ownSeed: !active.watchOnly && !active.multisig && !active.seedless && active.hardwareDeviceType === '',
      siteUrl,
    });
  const balance = useQuery({
    queryKey: ['solana', 'balance', active?.id ?? ''],
    queryFn: async () => (await manager.getSolanaBalance({})).balanceSats,
    enabled: shown && hasAddress,
    refetchInterval: balanceMs,
  });
  const open = useCallback(() => {
    if (hasAddress || addAddress === null) {
      window.open(siteUrl, '_blank', 'noopener,noreferrer');
      return;
    }
    // The passkey step can outlast the click, so the tab opens now and gets the site after it.
    const tab = window.open('about:blank', '_blank');
    if (tab !== null) {
      tab.opener = null;
    }
    addAddress().then(
      () => {
        void queryClient.invalidateQueries({ queryKey: ['solana'] });
        tab?.location.replace(siteUrl);
      },
      (err: unknown) => {
        tab?.close();
        if (err instanceof DOMException && err.name === 'NotAllowedError') {
          return;
        }
        notifications.add({ title: 'Solana', content: err instanceof Error ? err.message : String(err), kind: 'error', links: [] });
      },
    );
  }, [hasAddress, addAddress, siteUrl, queryClient]);
  if (!shown) {
    return null;
  }
  return { balanceSats: balance.data, open };
}
