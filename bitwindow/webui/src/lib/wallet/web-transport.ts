import { Code, ConnectError, type Transport } from '@connectrpc/connect';
import { createConnectTransport } from '@connectrpc/connect-web';

/** Sends the cookies. The load balancer refuses a call over its limit with a 429 that is no Connect error, so this gives it a clear text. */
async function webFetch(input: RequestInfo | URL, init?: RequestInit): Promise<Response> {
  const res = await fetch(input, { ...init, credentials: 'include' });
  if (res.status === 429 && !res.headers.get('content-type')?.startsWith('application/json')) {
    await res.body?.cancel();
    throw new ConnectError('The server got too many requests. Try again in one minute.', Code.ResourceExhausted);
  }
  return res;
}

/** A transport to the web API that sends the session and ceremony cookies with each call. */
export function webTransport(baseUrl: string): Transport {
  return createConnectTransport({
    baseUrl,
    useBinaryFormat: true,
    fetch: webFetch,
  });
}
