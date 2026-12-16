import { Code, ConnectError, type Interceptor, type Transport } from '@connectrpc/connect';
import { createConnectTransport } from '@connectrpc/connect-web';

export function authInterceptor(token: () => string | null, onUnauthenticated: () => void): Interceptor {
  const check = (err: unknown) => {
    if (ConnectError.from(err).code === Code.Unauthenticated) {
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

export function createAppTransport(token: () => string | null, onUnauthenticated: () => void): Transport {
  return createConnectTransport({
    baseUrl: '',
    useBinaryFormat: true,
    interceptors: [authInterceptor(token, onUnauthenticated)],
    fetch: (input, init) => fetch(input, { ...init, credentials: 'omit', referrerPolicy: 'no-referrer' }),
  });
}
