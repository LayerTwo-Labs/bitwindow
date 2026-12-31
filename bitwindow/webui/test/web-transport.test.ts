import { Code, ConnectError, createClient } from '@connectrpc/connect';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { AuthService } from '@/gen/web/v1/auth_pb';
import { retryRead } from '@/lib/rpc';
import { webTransport } from '@/lib/wallet/web-transport';

const getSession = () =>
  createClient(AuthService, webTransport('https://wallet.example/api'))
    .getSession({})
    .then(() => null, (err: unknown) => ConnectError.from(err));

describe('webTransport', () => {
  afterEach(() => vi.unstubAllGlobals());

  it('gives a clear error for a 429 of the load balancer, and no read tries again', async () => {
    vi.stubGlobal('fetch', vi.fn(async () => new Response('Too Many Requests', { status: 429, headers: { 'content-type': 'text/html' } })));
    const err = await getSession();
    expect(err?.code).toBe(Code.ResourceExhausted);
    expect(err?.rawMessage).toBe('The server got too many requests. Try again in one minute.');
    expect(retryRead(0, err)).toBe(false);
  });

  it('keeps the text of a Connect error with status 429', async () => {
    const body = JSON.stringify({ code: 'resource_exhausted', message: 'too many calls: try again in a few seconds' });
    vi.stubGlobal('fetch', vi.fn(async () => new Response(body, { status: 429, headers: { 'content-type': 'application/json' } })));
    expect((await getSession())?.rawMessage).toBe('too many calls: try again in a few seconds');
  });
});
