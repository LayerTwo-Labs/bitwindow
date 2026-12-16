'use client';

import { Code, ConnectError, createClient } from '@connectrpc/connect';
import { useRouter } from 'next/navigation';
import { useState, type FormEvent } from 'react';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { Button, Card, InlineError, TextInput } from '@/components/ui';
import { storeToken } from '@/lib/token';
import { createAppTransport } from '@/lib/transport';

/** Checks a token with one authed call. It returns the error text, or null when drivechaind takes the token. */
export async function checkToken(token: string): Promise<string | null> {
  const client = createClient(
    WalletManagerService,
    createAppTransport(
      () => token,
      () => {},
    ),
  );
  try {
    await client.getWalletStatus({});
    return null;
  } catch (err) {
    const connectErr = ConnectError.from(err);
    if (connectErr.code === Code.Unauthenticated) {
      return 'drivechaind refused the token.';
    }
    return `Could not reach drivechaind: ${connectErr.rawMessage}`;
  }
}

export function LoginForm({ check = checkToken }: { check?: (token: string) => Promise<string | null> }) {
  const router = useRouter();
  const [token, setToken] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const value = token.trim();
    if (!value) {
      setError('Paste the token first.');
      return;
    }
    setBusy(true);
    setError(null);
    const failure = await check(value);
    setBusy(false);
    if (failure) {
      setError(failure);
      return;
    }
    storeToken(value);
    setToken('');
    router.replace('/');
  };

  return (
    <Card className="w-[380px]">
      <form className="flex flex-col p-[17px]" onSubmit={submit}>
        <h1 className="text-[16px] leading-[22px] font-semibold">Sign in to BitWindow</h1>
        <label htmlFor="token" className="mt-[15px] mb-[7px] text-[12px] font-semibold">
          Login token
        </label>
        <TextInput
          id="token"
          name="token"
          type="password"
          autoFocus
          value={token}
          onChange={(e) => setToken(e.target.value)}
          className="rounded-[10px]!"
        />
        <Button type="submit" busy={busy} className="mt-4">
          Sign in
        </Button>
        {error && (
          <div className="mt-3">
            <InlineError>{error}</InlineError>
          </div>
        )}
        <p className="mt-4 text-[13px] leading-[17px] text-ink-2">
          drivechaind prints the path of its cookie file when it starts. Paste the token from that file here.
        </p>
      </form>
    </Card>
  );
}
