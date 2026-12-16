import { create, fromBinary, toBinary } from '@bufbuild/protobuf';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { LoginRequestSchema, LoginResponseSchema } from '@/gen/localauth/v1/auth_pb';
import { login } from '@/components/login-form';

afterEach(() => {
  vi.unstubAllGlobals();
});

function stubFetch(respond: (auth: string | null) => Response) {
  const calls: { url: string; auth: string | null }[] = [];
  vi.stubGlobal(
    'fetch',
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const auth = new Headers(init?.headers).get('Authorization');
      calls.push({ url: String(input), auth });
      fromBinary(LoginRequestSchema, new Uint8Array(await new Response(init?.body).arrayBuffer()));
      return respond(auth);
    }),
  );
  return calls;
}

describe('login', () => {
  it('trades the cookie token for a session token', async () => {
    const calls = stubFetch(
      () =>
        new Response(toBinary(LoginResponseSchema, create(LoginResponseSchema, { sessionToken: 'session' })), {
          headers: { 'Content-Type': 'application/proto' },
        }),
    );
    expect(await login('cookie')).toEqual({ sessionToken: 'session' });
    expect(calls).toEqual([{ url: '/localauth.v1.AuthService/Login', auth: 'Bearer cookie' }]);
  });

  it('reports a refused cookie token', async () => {
    stubFetch(
      () =>
        new Response(JSON.stringify({ code: 'unauthenticated', message: 'no' }), {
          status: 401,
          headers: { 'Content-Type': 'application/json' },
        }),
    );
    expect(await login('wrong')).toEqual({ error: 'drivechaind refused the token.' });
  });
});
