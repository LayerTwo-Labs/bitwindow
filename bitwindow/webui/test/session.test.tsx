import { create, toBinary } from '@bufbuild/protobuf';
import { cleanup, render, waitFor } from '@testing-library/react';
import { useEffect } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { BitwindowdService, GetSyncInfoResponseSchema } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { LoginResponseSchema, LogoutResponseSchema } from '@/gen/localauth/v1/auth_pb';
import { RpcProvider, useBitwindowdClient } from '@/lib/rpc';
import { login, logout } from '@/lib/session';
import { readSession, storeSession, subscribeSession } from '@/lib/token';

const replace = vi.fn();
vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ replace }) }));

const bitwindowdUrl = 'http://localhost:30301';

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
  localStorage.clear();
  replace.mockReset();
});

type Call = { url: string; auth: string | null };

function proto(bytes: Uint8Array): Response {
  return new Response(bytes as Uint8Array<ArrayBuffer>, { headers: { 'Content-Type': 'application/proto' } });
}

function refuse(code: string, status: number): Response {
  return new Response(JSON.stringify({ code, message: 'no' }), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

function stubFetch(respond: (call: Call) => Response) {
  const calls: Call[] = [];
  vi.stubGlobal(
    'fetch',
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input);
      if (url === '/webui-config.json') {
        return new Response(JSON.stringify({ bitwindowdUrl }), { headers: { 'Content-Type': 'application/json' } });
      }
      const call = { url, auth: new Headers(init?.headers).get('Authorization') };
      calls.push(call);
      return respond(call);
    }),
  );
  return calls;
}

function loginAs(token: string) {
  return proto(toBinary(LoginResponseSchema, create(LoginResponseSchema, { sessionToken: token })));
}

const logoutOk = () => proto(toBinary(LogoutResponseSchema, create(LogoutResponseSchema)));

describe('login', () => {
  it('trades the cookie token for a session on both listeners', async () => {
    const calls = stubFetch(({ url }) => loginAs(url.startsWith(bitwindowdUrl) ? 'session-b' : 'session-a'));
    expect(await login('cookie')).toEqual({
      session: { drivechaind: 'session-a', bitwindowd: 'session-b', bitwindowdUrl },
    });
    expect(calls).toEqual([
      { url: '/localauth.v1.AuthService/Login', auth: 'Bearer cookie' },
      { url: `${bitwindowdUrl}/localauth.v1.AuthService/Login`, auth: 'Bearer cookie' },
    ]);
  });

  it('reports a refused cookie token', async () => {
    stubFetch(() => refuse('unauthenticated', 401));
    expect(await login('wrong')).toEqual({ error: 'drivechaind refused the token.' });
  });

  it('ends the drivechaind session when bitwindowd refuses', async () => {
    const calls = stubFetch(({ url }) => {
      if (url.startsWith(bitwindowdUrl)) {
        return refuse('unauthenticated', 401);
      }
      return url.endsWith('/Logout') ? logoutOk() : loginAs('session-a');
    });
    expect(await login('cookie')).toEqual({ error: 'bitwindowd refused the token.' });
    expect(calls).toContainEqual({ url: '/localauth.v1.AuthService/Logout', auth: 'Bearer session-a' });
  });

  it('reports a bitwindowd it cannot reach', async () => {
    stubFetch(({ url }) => {
      if (url.startsWith(bitwindowdUrl)) {
        throw new TypeError('Failed to fetch');
      }
      return url.endsWith('/Logout') ? logoutOk() : loginAs('session-a');
    });
    const result = await login('cookie');
    expect(result).toEqual({ error: expect.stringMatching(/^Could not reach bitwindowd: /) });
  });
});

describe('logout', () => {
  const session = { drivechaind: 'session-a', bitwindowd: 'session-b', bitwindowdUrl };

  it('ends the session on both listeners', async () => {
    const calls = stubFetch(() => logoutOk());
    await logout(session);
    expect(calls).toEqual([
      { url: '/localauth.v1.AuthService/Logout', auth: 'Bearer session-a' },
      { url: `${bitwindowdUrl}/localauth.v1.AuthService/Logout`, auth: 'Bearer session-b' },
    ]);
  });

  it('accepts a session that already ended', async () => {
    stubFetch(({ url }) => (url.startsWith(bitwindowdUrl) ? refuse('unauthenticated', 401) : logoutOk()));
    await expect(logout(session)).resolves.toBeUndefined();
  });

  it('reports a listener it cannot reach', async () => {
    stubFetch(({ url }) => (url.startsWith(bitwindowdUrl) ? refuse('unavailable', 503) : logoutOk()));
    await expect(logout(session)).rejects.toThrow();
  });
});

function SyncInfo() {
  const client = useBitwindowdClient(BitwindowdService);
  useEffect(() => {
    client.getSyncInfo({}).catch(() => {});
  }, [client]);
  return null;
}

describe('RpcProvider', () => {
  it('sends the bitwindowd token to the bitwindowd origin', async () => {
    storeSession({ drivechaind: 'session-a', bitwindowd: 'session-b', bitwindowdUrl });
    const calls = stubFetch(() => proto(toBinary(GetSyncInfoResponseSchema, create(GetSyncInfoResponseSchema))));
    render(
      <RpcProvider>
        <SyncInfo />
      </RpcProvider>,
    );
    await waitFor(() =>
      expect(calls).toEqual([
        { url: `${bitwindowdUrl}/bitwindowd.v1.BitwindowdService/GetSyncInfo`, auth: 'Bearer session-b' },
      ]),
    );
  });

  it('ends both sessions when one listener ends its session', async () => {
    storeSession({ drivechaind: 'session-a', bitwindowd: 'session-b', bitwindowdUrl });
    const calls = stubFetch(({ url }) => (url.endsWith('/Logout') ? logoutOk() : refuse('unauthenticated', 401)));
    render(
      <RpcProvider>
        <SyncInfo />
      </RpcProvider>,
    );
    await waitFor(() => expect(replace).toHaveBeenCalledWith('/login'));
    expect(readSession()).toBeNull();
    expect(localStorage.getItem('bitwindow.session')).toBeNull();
    expect(calls).toContainEqual({ url: '/localauth.v1.AuthService/Logout', auth: 'Bearer session-a' });
    expect(calls).toContainEqual({
      url: `${bitwindowdUrl}/localauth.v1.AuthService/Logout`,
      auth: 'Bearer session-b',
    });
  });
});

describe('session storage', () => {
  it('keeps the session in localStorage for new tabs', () => {
    const session = { drivechaind: 'session-a', bitwindowd: 'session-b', bitwindowdUrl };
    storeSession(session);
    expect(JSON.parse(localStorage.getItem('bitwindow.session') ?? 'null')).toEqual(session);
    expect(sessionStorage.length).toBe(0);
  });

  it('follows a sign-out in another tab', () => {
    storeSession({ drivechaind: 'session-a', bitwindowd: 'session-b', bitwindowdUrl });
    const changed = vi.fn();
    const unsubscribe = subscribeSession(changed);
    localStorage.removeItem('bitwindow.session');
    window.dispatchEvent(new StorageEvent('storage', { key: 'bitwindow.session' }));
    expect(changed).toHaveBeenCalledTimes(1);
    expect(readSession()).toBeNull();
    window.dispatchEvent(new StorageEvent('storage', { key: 'other' }));
    expect(changed).toHaveBeenCalledTimes(1);
    unsubscribe();
    window.dispatchEvent(new StorageEvent('storage', { key: 'bitwindow.session' }));
    expect(changed).toHaveBeenCalledTimes(1);
  });
});
