import { findPowNonce } from '@/lib/wallet/truthcoin-tx';
import { loadWalletCore, type TruthcoinTrade, type TruthcoinTxPow, truthcoinTradePowNonce } from '@/lib/wallet-core';

self.onmessage = async (event: MessageEvent<{ trade: TruthcoinTrade; pow: TruthcoinTxPow }>) => {
  const { trade, pow } = event.data;
  try {
    await loadWalletCore();
    postMessage({ nonce: await findPowNonce((start, count) => truthcoinTradePowNonce(trade, pow, start, count)) });
  } catch (err) {
    postMessage({ error: err instanceof Error ? err.message : String(err) });
  }
};
