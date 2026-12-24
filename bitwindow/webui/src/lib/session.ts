import { Code, ConnectError, createClient } from '@connectrpc/connect';
import { AuthService } from '@/gen/localauth/v1/auth_pb';
import type { Session } from '@/lib/token';
import { createAppTransport, type Listener } from '@/lib/transport';

export type LoginResult = { session: Session } | { error: string };

const configPath = '/webui-config.json';

function authClient(origin: string, token: string) {
  return createClient(
    AuthService,
    createAppTransport(
      () => origin,
      () => token,
      () => {},
    ),
  );
}

/** Reads the bitwindowd origin that drivechaind gives the page. */
export async function readBitwindowdUrl(): Promise<string> {
  const res = await fetch(configPath, { credentials: 'omit', cache: 'no-store' });
  if (!res.ok) {
    throw new Error(`${configPath} gave HTTP ${res.status}`);
  }
  const config = (await res.json()) as { bitwindowdUrl?: unknown };
  if (typeof config.bitwindowdUrl !== 'string' || config.bitwindowdUrl === '') {
    throw new Error(`${configPath} has no bitwindowdUrl`);
  }
  return config.bitwindowdUrl;
}

async function loginTo(listener: Listener, origin: string, cookieToken: string): Promise<string> {
  try {
    const { sessionToken } = await authClient(origin, cookieToken).login({});
    return sessionToken;
  } catch (err) {
    const connectErr = ConnectError.from(err);
    if (connectErr.code === Code.Unauthenticated) {
      throw new Error(`${listener} refused the token.`);
    }
    throw new Error(`Could not reach ${listener}: ${connectErr.rawMessage}`);
  }
}

/** Trades the cookie token for a web session on drivechaind and one on bitwindowd. */
export async function login(cookieToken: string): Promise<LoginResult> {
  let bitwindowdUrl: string;
  try {
    bitwindowdUrl = await readBitwindowdUrl();
  } catch (err) {
    return { error: `Could not read the page config: ${(err as Error).message}` };
  }
  const [drivechaind, bitwindowd] = await Promise.allSettled([
    loginTo('drivechaind', '', cookieToken),
    loginTo('bitwindowd', bitwindowdUrl, cookieToken),
  ]);
  if (drivechaind.status === 'fulfilled' && bitwindowd.status === 'fulfilled') {
    return { session: { drivechaind: drivechaind.value, bitwindowd: bitwindowd.value, bitwindowdUrl } };
  }
  const ends: Promise<unknown>[] = [];
  if (drivechaind.status === 'fulfilled') {
    ends.push(authClient('', drivechaind.value).logout({}));
  }
  if (bitwindowd.status === 'fulfilled') {
    ends.push(authClient(bitwindowdUrl, bitwindowd.value).logout({}));
  }
  await Promise.allSettled(ends);
  const failed = [drivechaind, bitwindowd].find((r) => r.status === 'rejected');
  return { error: (failed?.reason as Error).message };
}

/** Ends the web session on both listeners. A session that already ended gives no error. */
export async function logout(session: Session): Promise<void> {
  const results = await Promise.allSettled([
    authClient('', session.drivechaind).logout({}),
    authClient(session.bitwindowdUrl, session.bitwindowd).logout({}),
  ]);
  for (const r of results) {
    if (r.status === 'rejected' && ConnectError.from(r.reason).code !== Code.Unauthenticated) {
      throw r.reason;
    }
  }
}
