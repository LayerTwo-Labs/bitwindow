'use client';

import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { CardError, Row } from '@/components/modern/parts';
import { usePublicSession } from '@/lib/rpc';

/** Signs in to an account with a passkey that already exists. A draft row: it has no design yet. */
export function PasskeySignInRow() {
  const session = usePublicSession();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const signIn = async () => {
    setBusy(true);
    setError(null);
    try {
      await session.signIn();
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };
  return (
    <>
      <Row icon="key" title="Sign In with Passkey" onClick={busy ? null : () => void signIn()} />
      <CardError error={error} />
    </>
  );
}
