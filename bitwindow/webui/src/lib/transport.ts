import { Code, ConnectError, type Interceptor, type Transport } from '@connectrpc/connect';
import { createConnectTransport } from '@connectrpc/connect-web';

export type Listener = 'drivechaind' | 'bitwindowd';

export const keepAliveGapMs = 5 * 60_000;

/**
 * Returns a hook for each finished call. A call on one listener touches the other listener when the other had no
 * call for gapMs, so the idle timers of the two web sessions stay together.
 */
export function keepAlive(
  touch: (listener: Listener) => Promise<void>,
  now: () => number = Date.now,
  gapMs = keepAliveGapMs,
): (used: Listener) => void {
  const last: Record<Listener, number> = { drivechaind: now(), bitwindowd: now() };
  return (used) => {
    const t = now();
    last[used] = t;
    const other: Listener = used === 'drivechaind' ? 'bitwindowd' : 'drivechaind';
    if (t - last[other] < gapMs) {
      return;
    }
    const before = last[other];
    last[other] = t;
    touch(other).catch(() => {
      last[other] = before;
    });
  };
}

/** The message of a wrong backup password. It comes back as Unauthenticated, but the session stays. */
export const wrongPasswordMessage = 'incorrect password';

export function authInterceptor(
  token: () => string | null,
  onUnauthenticated: () => void,
  onCall: () => void = () => {},
): Interceptor {
  const check = (err: unknown) => {
    const e = ConnectError.from(err);
    if (e.code === Code.Unauthenticated && e.rawMessage !== wrongPasswordMessage) {
      onUnauthenticated();
    }
  };
  return (next) => async (req) => {
    const value = token();
    if (value) {
      req.header.set('Authorization', `Bearer ${value}`);
    }
    let res: Awaited<ReturnType<typeof next>>;
    try {
      res = await next(req);
    } catch (err) {
      check(err);
      throw err;
    }
    onCall();
    if (!res.stream) {
      return res;
    }
    const messages = res.message;
    return {
      ...res,
      message: (async function* () {
        try {
          yield* messages;
        } catch (err) {
          check(err);
          throw err;
        }
      })(),
    };
  };
}

/** Builds a transport to one listener. origin gives the listener origin at call time; '' is the page origin. */
export function createAppTransport(
  origin: () => string,
  token: () => string | null,
  onUnauthenticated: () => void,
  onCall?: () => void,
): Transport {
  return createConnectTransport({
    baseUrl: '',
    useBinaryFormat: true,
    interceptors: [authInterceptor(token, onUnauthenticated, onCall)],
    fetch: (input, init) =>
      fetch(`${origin()}${String(input)}`, { ...init, credentials: 'omit', referrerPolicy: 'no-referrer' }),
  });
}
