import { findPowNonce } from '@/lib/wallet/truthcoin-tx';
import { type AccountChallenge, accountPowCounter } from '@/lib/wallet-core';

/** Searches the counter of an account challenge in steps of a few Argon2id hashes. Needs loadWalletCore. */
export function solveAccountChallenge(challenge: AccountChallenge): Promise<bigint> {
  return findPowNonce((start, count) => accountPowCounter(challenge, start, count), 8n);
}
