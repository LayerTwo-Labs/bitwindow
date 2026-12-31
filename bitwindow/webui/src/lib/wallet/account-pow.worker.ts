import { solveAccountChallenge } from '@/lib/wallet/account-pow-search';
import { type AccountChallenge, loadWalletCore } from '@/lib/wallet-core';

self.onmessage = async (event: MessageEvent<AccountChallenge>) => {
  try {
    await loadWalletCore();
    postMessage({ counter: await solveAccountChallenge(event.data) });
  } catch (err) {
    postMessage({ error: err instanceof Error ? err.message : String(err) });
  }
};
