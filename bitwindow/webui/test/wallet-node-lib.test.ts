import { createRouterTransport } from '@connectrpc/connect';
import { describe, expect, it } from 'vitest';
import { WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { depositFeeSats } from '@/lib/deposit';
import { connectNodeWallet } from '@/lib/wallet';

describe('node wallet', () => {
  it('prices a deposit by its fee rate', async () => {
    const deposits: bigint[] = [];
    const drivechaind = createRouterTransport(({ service }) => {
      service(WalletManagerService, {
        getWalletStatus: () => ({ state: WalletState.UNLOCKED, activeWalletId: 'w' }),
        estimateFee: () => ({ satPerVbyte: 3 }),
        createDeposit: (req) => {
          deposits.push(req.feeSats);
          return { txid: 'ab' };
        },
      });
    });
    const wallet = await connectNodeWallet({ drivechaind, bitwindowd: drivechaind });
    expect(wallet.isUnlocked()).toBe(true);
    expect(await wallet.previewDeposit(9, 's9_x', 10_000n, 2)).toEqual({
      feeSats: depositFeeSats(2),
      totalSats: 10_000n + depositFeeSats(2),
      changeSats: 0n,
    });
    expect(await wallet.depositToSidechain(9, 's9_x', 10_000n)).toBe('ab');
    expect(deposits).toEqual([depositFeeSats(3)]);
  });
});
