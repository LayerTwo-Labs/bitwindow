'use client';

import { useEffect, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Button, Row } from '@/components/modern/parts';
import { Step } from '@/components/modern/step';
import { generateWalletPath, pasteSeedPath } from '@/components/no-wallet';
import { useAppRouter } from '@/lib/app-router';
import { usePublicSession } from '@/lib/rpc';

type LandingAction = 'continue' | 'otherDevice' | 'create' | 'retry';

/** The first page of public mode while signed out. Signs in, or offers a new passkey when the user has none. */
export function PasskeyLanding({ startError }: { startError?: string | null }) {
  const session = usePublicSession();
  const [busy, setBusy] = useState<LandingAction | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [noPasskey, setNoPasskey] = useState(false);
  useEffect(() => session.prepareAccount(noPasskey), [session, noPasskey]);
  const run = async (action: LandingAction) => {
    setBusy(action);
    setError(null);
    try {
      switch (action) {
        case 'continue':
          setNoPasskey((await session.continueWithPasskey()) === 'noPasskeyFound');
          break;
        case 'retry':
          setNoPasskey((await session.signInWithExistingPasskey()) === 'noPasskeyFound');
          break;
        case 'otherDevice':
          await session.signInFromOtherDevice();
          break;
        case 'create':
          await session.createPasskey();
          break;
      }
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(null);
    }
  };
  const link = (label: string, action: LandingAction) => (
    <button
      type="button"
      disabled={busy !== null}
      onClick={() => void run(action)}
      className="self-center pt-2 text-[14px] leading-[1.25] text-ink-2 underline hover:text-ink disabled:opacity-50"
    >
      {label}
    </button>
  );
  return (
    <main className="flex h-dvh bg-canvas sm:px-6">
      {noPasskey ? (
        <Step
          title="No Passkey Found"
          text="This device has no BitWindow passkey. Make a new one to start a new wallet."
          busy={busy !== null}
          error={error}
          buttons={
            <>
              <Button label="Create a Passkey" loading={busy === 'create'} onClick={busy === null ? () => void run('create') : null} />
              {link('Try again with an existing passkey', 'retry')}
            </>
          }
        />
      ) : (
        <Step
          title="Welcome to BitWindow"
          text="Your passkey opens your wallet on this device. BitWindow never sees your seed phrase."
          busy={busy !== null}
          error={error ?? startError}
          buttons={
            <>
              <Button label="Continue with Passkey" loading={busy === 'continue'} onClick={busy === null ? () => void run('continue') : null} />
              {link('Use a passkey from another device', 'otherDevice')}
            </>
          }
        />
      )}
    </main>
  );
}

/** Shown after the passkey while the account has no wallet. */
export function SetUpPasskeyWallet() {
  const router = useAppRouter();
  return (
    <Step title="Set Up Your Wallet">
      <Row icon="plus" title="Create a Wallet" subtitle="New seed phrase, kept with your passkey" onClick={() => router.push(generateWalletPath)} />
      <Row icon="arrowDown" title="Paste a Seed Phrase" subtitle="12 or 24 words" onClick={() => router.push(pasteSeedPath)} />
    </Step>
  );
}
