/** The BIP300 slot of the Solana sidechain. */
export const solanaSlot = 8;

/** Lamports in one satoshi: 1 SOL is 1 BTC. */
export const lamportsPerSat = 10n;

/** The whole satoshis in lamports. */
export function lamportsToSats(lamports: bigint): bigint {
  return lamports / lamportsPerSat;
}

/** The api path of the Solana RPC forward of the gateway. */
export const solanaForwardPath = '/solana';

/** The JSON-RPC body of a confirmed getBalance of address. */
export function getBalanceBody(address: string): string {
  return JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'getBalance', params: [address, { commitment: 'confirmed' }] });
}

/** The lamports of a getBalance answer. */
export function parseGetBalance(text: string): bigint {
  const answer = JSON.parse(text) as { result?: { value?: unknown }; error?: { code?: number; message?: string } };
  if (answer.error) {
    throw new Error(`the Solana RPC answered ${answer.error.code}: ${answer.error.message}`);
  }
  const value = answer.result?.value;
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0) {
    throw new Error('the Solana RPC answer holds no balance');
  }
  return BigInt(value);
}

/** The confirmed satoshis of address, through the Solana RPC forward at gatewayUrl. */
export async function forwardBalanceSats(gatewayUrl: string, address: string, signal?: AbortSignal): Promise<bigint> {
  const res = await fetch(`${gatewayUrl}${solanaForwardPath}`, {
    method: 'POST',
    credentials: 'include',
    headers: { 'Content-Type': 'application/json' },
    body: getBalanceBody(address),
    signal,
  });
  const text = await res.text();
  if (!res.ok) {
    throw new Error(text.trim() || `the Solana RPC forward answered HTTP ${res.status}`);
  }
  return lamportsToSats(parseGetBalance(text));
}

/** True where the Solana row shows: on eCash, with slot 8 active, for a wallet with its own seed, when the catalog names the site. */
export function solanaShown(p: { networkId: string; activeSlots: ReadonlySet<number> | null; ownSeed: boolean; siteUrl: string }): boolean {
  return p.networkId === 'ecash' && (p.activeSlots?.has(solanaSlot) ?? false) && p.ownSeed && p.siteUrl !== '';
}
