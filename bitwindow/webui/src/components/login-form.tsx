'use client';

import { type FormEvent, useState } from 'react';
import { Button, Card, InlineError, TextInput } from '@/components/ui';
import { useAppRouter } from '@/lib/app-router';
import { type LoginResult, login } from '@/lib/session';
import { storeSession } from '@/lib/token';

export function LoginForm({ logIn = login }: { logIn?: (cookieToken: string) => Promise<LoginResult> }) {
  const router = useAppRouter();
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
    const result = await logIn(value);
    setBusy(false);
    setToken('');
    if ('error' in result) {
      setError(result.error);
      return;
    }
    storeSession(result.session);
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
