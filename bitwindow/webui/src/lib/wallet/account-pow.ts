import type { Challenge } from '@/gen/web/v1/challenge_pb';
import type { AccountChallenge } from '@/lib/wallet-core';

/** Finds the counter that solves an account challenge. */
export type AccountPow = (challenge: AccountChallenge) => Promise<bigint>;

/** The header that carries the solved challenge on BeginRegistration with no session. */
export const proofHeader = 'Bw-Proof';

/** The solver input of a server challenge. */
export function accountChallenge(challenge: Challenge): AccountChallenge {
  if (challenge.argon2 === undefined) {
    throw new Error('the account challenge has no Argon2id parameters');
  }
  return {
    nonce: challenge.nonce,
    difficultyBits: challenge.difficultyBits,
    memoryKib: challenge.argon2.memoryKib,
    iterations: challenge.argon2.iterations,
    parallelism: challenge.argon2.parallelism,
    hashBytes: challenge.argon2.hashBytes,
  };
}

/** Searches the counter in a Web Worker, so the page stays responsive. */
export const workerAccountPow: AccountPow = (challenge) =>
  new Promise((resolve, reject) => {
    const worker = new Worker(new URL('./account-pow.worker.ts', import.meta.url), { type: 'module' });
    worker.onmessage = (event: MessageEvent<{ counter?: bigint; error?: string }>) => {
      worker.terminate();
      if (event.data.counter === undefined) {
        reject(new Error(event.data.error ?? 'the account challenge search stopped'));
        return;
      }
      resolve(event.data.counter);
    };
    worker.onerror = (event) => {
      worker.terminate();
      reject(new Error(event.message));
    };
    worker.postMessage(challenge);
  });
