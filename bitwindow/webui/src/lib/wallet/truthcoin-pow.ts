import type { TruthcoinTrade, TruthcoinTxPow } from '@/lib/wallet-core';

/** Finds the TX-PoW nonce of a trade. */
export type PowNonce = (trade: TruthcoinTrade, pow: TruthcoinTxPow) => Promise<bigint>;

/** Searches the TX-PoW nonce in a Web Worker, so the page stays responsive. */
export const workerPowNonce: PowNonce = (trade, pow) =>
  new Promise((resolve, reject) => {
    const worker = new Worker(new URL('./truthcoin-pow.worker.ts', import.meta.url), { type: 'module' });
    worker.onmessage = (event: MessageEvent<{ nonce?: bigint; error?: string }>) => {
      worker.terminate();
      if (event.data.nonce === undefined) {
        reject(new Error(event.data.error ?? 'the TX-PoW search stopped'));
        return;
      }
      resolve(event.data.nonce);
    };
    worker.onerror = (event) => {
      worker.terminate();
      reject(new Error(event.message));
    };
    worker.postMessage({ trade, pow });
  });
