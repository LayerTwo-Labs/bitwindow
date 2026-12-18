import { Code, ConnectError, createClient, createRouterTransport } from '@connectrpc/connect';
import { describe, expect, it, vi } from 'vitest';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { authInterceptor, keepAlive, wrongPasswordMessage } from '@/lib/transport';

function setup(token: string | null, fail: boolean) {
  const seen: (string | null)[] = [];
  const onUnauth = vi.fn();
  const transport = createRouterTransport(
    ({ service }) => {
      service(WalletManagerService, {
        getWalletStatus(_req, ctx) {
          seen.push(ctx.requestHeader.get('Authorization'));
          if (fail) {
            throw new ConnectError('no', Code.Unauthenticated);
          }
          return {};
        },
        async *watchBalance(_req, ctx) {
          seen.push(ctx.requestHeader.get('Authorization'));
          yield {};
          if (fail) {
            throw new ConnectError('no', Code.Unauthenticated);
          }
        },
      });
    },
    { transport: { interceptors: [authInterceptor(() => token, onUnauth)] } },
  );
  return { client: createClient(WalletManagerService, transport), seen, onUnauth };
}

describe('authInterceptor', () => {
  it('sends the bearer token', async () => {
    const { client, seen, onUnauth } = setup('abc', false);
    await client.getWalletStatus({});
    expect(seen).toEqual(['Bearer abc']);
    expect(onUnauth).not.toHaveBeenCalled();
  });

  it('sends no header without a token', async () => {
    const { client, seen } = setup(null, false);
    await client.getWalletStatus({});
    expect(seen).toEqual([null]);
  });

  it('signs out on Unauthenticated from a unary call', async () => {
    const { client, onUnauth } = setup('abc', true);
    await expect(client.getWalletStatus({})).rejects.toThrow();
    expect(onUnauth).toHaveBeenCalledOnce();
  });

  it('signs out on Unauthenticated inside a stream', async () => {
    const { client, seen, onUnauth } = setup('abc', true);
    const read = async () => {
      for await (const msg of client.watchBalance({})) {
        void msg;
      }
    };
    await expect(read()).rejects.toThrow();
    expect(seen).toEqual(['Bearer abc']);
    expect(onUnauth).toHaveBeenCalledOnce();
  });

  it('keeps the session on other errors', async () => {
    const onUnauth = vi.fn();
    const transport = createRouterTransport(
      ({ service }) => {
        service(WalletManagerService, {
          getWalletStatus() {
            throw new ConnectError('down', Code.Unavailable);
          },
        });
      },
      { transport: { interceptors: [authInterceptor(() => 'abc', onUnauth)] } },
    );
    await expect(createClient(WalletManagerService, transport).getWalletStatus({})).rejects.toThrow();
    expect(onUnauth).not.toHaveBeenCalled();
  });

  it('keeps the session on a wrong backup password, in a call and in a stream', async () => {
    const onUnauth = vi.fn();
    const transport = createRouterTransport(
      ({ service }) => {
        service(WalletManagerService, {
          getWalletStatus() {
            throw new ConnectError(wrongPasswordMessage, Code.Unauthenticated);
          },
          async *restoreWalletBackupStream() {
            yield {};
            throw new ConnectError(wrongPasswordMessage, Code.Unauthenticated);
          },
        });
      },
      { transport: { interceptors: [authInterceptor(() => 'abc', onUnauth)] } },
    );
    const client = createClient(WalletManagerService, transport);
    await expect(client.getWalletStatus({})).rejects.toThrow(wrongPasswordMessage);
    const read = async () => {
      for await (const msg of client.restoreWalletBackupStream({})) {
        void msg;
      }
    };
    await expect(read()).rejects.toThrow(wrongPasswordMessage);
    expect(onUnauth).not.toHaveBeenCalled();
  });
});

describe('keepAlive', () => {
  it('touches the other listener after a quiet gap', async () => {
    let now = 0;
    const touch = vi.fn().mockResolvedValue(undefined);
    const used = keepAlive(touch, () => now, 100);
    now = 50;
    used('drivechaind');
    expect(touch).not.toHaveBeenCalled();
    now = 120;
    used('drivechaind');
    expect(touch).toHaveBeenCalledExactlyOnceWith('bitwindowd');
    now = 150;
    used('drivechaind');
    expect(touch).toHaveBeenCalledOnce();
  });

  it('tries again after a failed touch', async () => {
    let now = 0;
    const touch = vi.fn().mockRejectedValue(new Error('down'));
    const used = keepAlive(touch, () => now, 100);
    now = 100;
    used('bitwindowd');
    await Promise.resolve();
    await Promise.resolve();
    now = 101;
    used('bitwindowd');
    expect(touch).toHaveBeenCalledTimes(2);
  });
});
