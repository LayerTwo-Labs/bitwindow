'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { generateWalletPath, pasteSeedPath } from '@/components/no-wallet';
import { Button, Row } from '@/components/modern/parts';
import { Step } from '@/components/modern/step';
import { usePublicSession } from '@/lib/rpc';

/** The first page of public mode while signed out. One button signs in, or makes a passkey. */
export function PasskeyLanding({ startError }: { startError?: string | null }) {
  const session = usePublicSession();
  const [busy, setBusy] = useState<'continue' | 'otherDevice' | null>(null);
  const [error, setError] = useState<string | null>(null);
  const run = async (which: 'continue' | 'otherDevice') => {
    setBusy(which);
    setError(null);
    try {
      if (which === 'continue') {
        await session.continueWithPasskey();
      } else {
        await session.signInFromOtherDevice();
      }
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(null);
    }
  };
  return (
    <main className="flex h-dvh bg-canvas sm:px-6">
      <Step
        title="Welcome to BitWindow"
        text="Your passkey opens your wallet on this device. BitWindow never sees your seed phrase."
        busy={busy !== null}
        error={error ?? startError}
        buttons={
          <>
            <Button label="Continue with Passkey" loading={busy === 'continue'} onClick={() => void run('continue')} />
            <button
              type="button"
              disabled={busy !== null}
              onClick={() => void run('otherDevice')}
              className="self-center pt-2 text-[14px] leading-[1.25] text-ink-2 underline hover:text-ink disabled:opacity-50"
            >
              Use a passkey from another device
            </button>
          </>
        }
      />
    </main>
  );
}

/** Shown after the passkey while the account has no wallet. */
export function SetUpPasskeyWallet() {
  const router = useRouter();
  return (
    <Step title="Set Up Your Wallet">
      <Row icon="plus" title="Create a Wallet" subtitle="New seed phrase, kept with your passkey" onClick={() => router.push(generateWalletPath)} />
      <Row icon="arrowDown" title="Paste a Seed Phrase" subtitle="12 or 24 words" onClick={() => router.push(pasteSeedPath)} />
    </Step>
  );
}
