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

/** The result of a JSON-RPC answer. Throws the RPC error. */
function rpcResult(text: string): unknown {
  const answer = JSON.parse(text) as { result?: unknown; error?: { code?: number; message?: string } };
  if (answer.error) {
    throw new Error(`the Solana RPC answered ${answer.error.code}: ${answer.error.message}`);
  }
  return answer.result;
}

/** The lamports of a getBalance answer. */
export function parseGetBalance(text: string): bigint {
  const value = (rpcResult(text) as { value?: unknown } | undefined)?.value;
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0) {
    throw new Error('the Solana RPC answer holds no balance');
  }
  return BigInt(value);
}

/**
 * The JSON-RPC body of a simulation of a base64 transaction, which reports the account of address. It keeps the blockhash, so a
 * transaction of another Solana network fails.
 */
export function simulateBody(transaction: string, address: string): string {
  return JSON.stringify({
    jsonrpc: '2.0',
    id: 1,
    method: 'simulateTransaction',
    params: [
      transaction,
      {
        encoding: 'base64',
        commitment: 'confirmed',
        sigVerify: false,
        replaceRecentBlockhash: false,
        accounts: { encoding: 'base64', addresses: [address] },
      },
    ],
  });
}

/** The JSON-RPC body that sends a signed base64 transaction. */
export function sendBody(transaction: string): string {
  return JSON.stringify({
    jsonrpc: '2.0',
    id: 1,
    method: 'sendTransaction',
    params: [transaction, { encoding: 'base64', preflightCommitment: 'confirmed' }],
  });
}

/** The result of one call through the Solana RPC forward at gatewayUrl. */
async function forward(gatewayUrl: string, body: string, signal?: AbortSignal): Promise<string> {
  const res = await fetch(`${gatewayUrl}${solanaForwardPath}`, {
    method: 'POST',
    credentials: 'include',
    headers: { 'Content-Type': 'application/json' },
    body,
    signal,
  });
  const text = await res.text();
  if (!res.ok) {
    throw new Error(text.trim() || `the Solana RPC forward answered HTTP ${res.status}`);
  }
  return text;
}

/** The confirmed satoshis of address, through the Solana RPC forward at gatewayUrl. */
export async function forwardBalanceSats(gatewayUrl: string, address: string, signal?: AbortSignal): Promise<bigint> {
  return lamportsToSats(parseGetBalance(await forward(gatewayUrl, getBalanceBody(address), signal)));
}

/** The simulateTransaction result of a base64 transaction, with the account of address. */
export async function forwardSimulate(gatewayUrl: string, transaction: string, address: string): Promise<unknown> {
  return rpcResult(await forward(gatewayUrl, simulateBody(transaction, address)));
}

/** Sends a signed base64 transaction. Returns its base58 signature. */
export async function forwardSend(gatewayUrl: string, transaction: string): Promise<string> {
  const signature = rpcResult(await forward(gatewayUrl, sendBody(transaction)));
  if (typeof signature !== 'string') {
    throw new Error('the Solana RPC answer holds no signature');
  }
  return signature;
}

/** True where the Solana row shows: on eCash, with slot 8 active, for a wallet with its own seed, when the catalog names the site. */
export function solanaShown(p: { networkId: string; activeSlots: ReadonlySet<number> | null; ownSeed: boolean; siteUrl: string }): boolean {
  return p.networkId === 'ecash' && (p.activeSlots?.has(solanaSlot) ?? false) && p.ownSeed && p.siteUrl !== '';
}
