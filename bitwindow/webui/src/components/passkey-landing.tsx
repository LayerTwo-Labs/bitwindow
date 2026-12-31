'use client';

import { useEffect, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Button, Row } from '@/components/modern/parts';
import { Step } from '@/components/modern/step';
import { generateWalletPath, pasteSeedPath } from '@/components/no-wallet';
import { useAppRouter } from '@/lib/app-router';
import { usePublicSession } from '@/lib/rpc';

type LandingAction = 'getStarted' | 'signIn' | 'otherDevice' | 'create';

/** The first page of public mode while signed out. Starts a new account, or signs in with a passkey the user has. */
export function PasskeyLanding() {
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
        case 'getStarted':
          await session.getStarted();
          break;
        case 'signIn':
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
  const button = (label: string, action: LandingAction, secondary = false) => (
    <Button
      key={action}
      label={label}
      secondary={secondary}
      loading={busy === action}
      onClick={busy === null ? () => void run(action) : null}
    />
  );
  const returning = session.usedPasskeyBefore;
  return (
    <main className="flex h-dvh bg-canvas sm:px-6">
      {noPasskey ? (
        <Step
          title="No Passkey Used"
          text="The sign-in did not finish. If you are new to BitWindow, create a passkey to start a new wallet."
          busy={busy !== null}
          error={error}
          buttons={
            <>
              {button('Create a Passkey', 'create')}
              {button('Try Again', 'signIn', true)}
              {button('Use a Passkey from Another Device', 'otherDevice', true)}
            </>
          }
        />
      ) : (
        <Step
          title="Welcome to BitWindow"
          text="A passkey opens your wallet. Get started to create one, or sign in with the passkey you have. BitWindow never sees your seed phrase."
          busy={busy !== null}
          error={error}
          buttons={
            returning ? (
              <>
                {button('Sign In', 'signIn')}
                {button('Get Started', 'getStarted', true)}
              </>
            ) : (
              <>
                {button('Get Started', 'getStarted')}
                {button('Sign In', 'signIn', true)}
              </>
            )
          }
        />
      )}
    </main>
  );
}

/** Shown when the session of this browser did not open. It offers no new account, because the user can have one. */
export function SessionFailed({ error }: { error: string }) {
  const session = usePublicSession();
  const [busy, setBusy] = useState<'retry' | 'signIn' | null>(null);
  const [signInError, setSignInError] = useState<string | null>(null);
  const run = async (action: 'retry' | 'signIn') => {
    setBusy(action);
    setSignInError(null);
    try {
      if (action === 'retry') {
        await session.start();
      } else {
        await session.signInWithExistingPasskey();
      }
    } catch (err) {
      setSignInError(errorText(err));
    } finally {
      setBusy(null);
    }
  };
  return (
    <main className="flex h-dvh bg-canvas sm:px-6">
      <Step
        title="Could Not Open Your Wallet"
        text="Your wallet and your coins are not changed."
        busy={busy !== null}
        error={signInError ?? error}
        buttons={
          <>
            <Button label="Try Again" loading={busy === 'retry'} onClick={busy === null ? () => void run('retry') : null} />
            <Button label="Sign In" secondary loading={busy === 'signIn'} onClick={busy === null ? () => void run('signIn') : null} />
          </>
        }
      />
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
