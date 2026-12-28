import { createRouterTransport } from '@connectrpc/connect';
import { describe, expect, it } from 'vitest';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { NodeWallet } from '@/lib/wallet/node-wallet';

function transports(calls: Record<string, unknown>) {
  const drivechaind = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      getWalletStatus: () => ({ state: WalletState.UNLOCKED, activeWalletId: 'w1' }),
      getBalance: () => ({ confirmedSats: 1500, unconfirmedSats: 20 }),
      listTransactions: () => ({
        transactions: [
          { txid: 'a', category: 'send', amountSats: -1000n, fee: -0.000002, confirmations: 3, blockHeight: 90, time: 1700n },
          { txid: 'a', category: 'receive', amountSats: 400n, confirmations: 3, blockHeight: 90, time: 1700n },
        ],
      }),
      getNewAddress: () => ({ address: 'bc1qnode' }),
      estimateFee: () => ({ satPerVbyte: 0 }),
      previewSend: (req) => {
        calls.preview = req;
        return { feeSats: 141n, outputs: [{ address: 'bc1qto', amountSats: 500n }, { isChange: true, amountSats: 77n }] };
      },
      sendTransaction: (req) => {
        calls.send = req;
        return { txid: 'sent' };
      },
      createDeposit: (req) => {
        calls.deposit = req;
        return { txid: 'dep' };
      },
    });
    service(ThunderService, {
      getBalance: () => ({ totalSats: 900n, availableSats: 700n }),
      withdraw: (req) => {
        calls.withdraw = req;
        return { txid: 'wd' };
      },
    });
  });
  const bitwindowd = createRouterTransport(({ service }) => {
    service(WalletService, {
      signMessage: (req) => {
        calls.sign = req;
        return { signature: 'sig' };
      },
    });
  });
  return { drivechaind, bitwindowd };
}

describe('NodeWallet', () => {
  it('reads balances, history and addresses from the node', async () => {
    const wallet = await NodeWallet.connect(transports({}));
    expect(wallet.kind).toBe('node');
    expect(wallet.isUnlocked()).toBe(true);
    expect(await wallet.balance('l1')).toEqual({ confirmedSats: 1500n, pendingSats: 20n });
    expect(await wallet.balance('thunder')).toEqual({ confirmedSats: 700n, pendingSats: 200n });
    expect(await wallet.transactions('l1')).toEqual([
      { txid: 'a', chain: 'l1', amountSats: -800n, feeSats: 200n, blockHeight: 90, time: 1700 },
    ]);
    expect(await wallet.receiveAddress('l1')).toBe('bc1qnode');
  });

  it('previews and sends at one fee rate, with the 1 sat/vB minimum', async () => {
    const calls: Record<string, unknown> = {};
    const wallet = await NodeWallet.connect(transports(calls));
    expect(await wallet.previewSend('l1', 'bc1qto', 500n)).toEqual({ feeSats: 141n, totalSats: 641n, changeSats: 77n });
    expect(calls.preview).toMatchObject({ destinations: { bc1qto: 500n }, feeRateSatPerVbyte: 1 });
    expect(await wallet.send('l1', 'bc1qto', 500n, 3)).toBe('sent');
    expect(calls.send).toMatchObject({ destinations: { bc1qto: 500n }, feeRateSatPerVbyte: 3 });
  });

  it('deposits, withdraws and signs through the node', async () => {
    const calls: Record<string, unknown> = {};
    const wallet = await NodeWallet.connect(transports(calls));
    expect(await wallet.depositToSidechain(9, 's9_abc', 1000n, 100n)).toBe('dep');
    expect(calls.deposit).toMatchObject({ slot: 9, destination: 's9_abc', amountSats: 1000n, feeSats: 100n });
    expect(await wallet.withdrawFromSidechain('thunder', 'bc1qto', 1000n, 10n, 20n)).toBe('wd');
    expect(calls.withdraw).toMatchObject({ address: 'bc1qto', amountSats: 1000n, sideFeeSats: 10n, mainFeeSats: 20n });
    expect(await wallet.signMessage('l1', ' bc1qnode ', 'hi')).toBe('sig');
    expect(calls.sign).toMatchObject({ walletId: 'w1', address: 'bc1qnode', message: 'hi' });
  });
});
