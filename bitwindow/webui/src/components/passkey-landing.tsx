import { useEffect, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { useCopy } from '@/components/modern/copy';
import { Button, Row } from '@/components/modern/parts';
import { Step } from '@/components/modern/step';
import { generateWalletPath, pasteSeedPath } from '@/components/no-wallet';
import { useRouter } from '@/lib/navigation';
import { usePublicSession } from '@/lib/rpc';
import { PasskeyNoAccount, PasskeyUnavailable } from '@/lib/wallet';

type LandingAction = 'getStarted' | 'signIn' | 'otherDevice' | 'create' | 'remove';

/** The first page of public mode while signed out. Starts a new account, or signs in with a passkey the user has. */
export function PasskeyLanding() {
  const session = usePublicSession();
  const [busy, setBusy] = useState<LandingAction | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [noPasskey, setNoPasskey] = useState(false);
  const [noAccount, setNoAccount] = useState<PasskeyNoAccount | null>(null);
  const [removed, setRemoved] = useState(false);
  const [unavailable, setUnavailable] = useState<LandingAction | null>(null);
  useEffect(() => session.prepareAccount(noPasskey || noAccount !== null), [session, noPasskey, noAccount]);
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
        case 'remove':
          await noAccount?.remove?.();
          setRemoved(true);
          return;
      }
      setUnavailable(null);
      setNoAccount(null);
    } catch (err) {
      if (err instanceof PasskeyUnavailable) {
        setUnavailable(action);
      } else if (err instanceof PasskeyNoAccount) {
        setUnavailable(null);
        setNoAccount(err);
        setRemoved(false);
      } else {
        setUnavailable(null);
        setError(errorText(err));
      }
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
      {unavailable !== null ? (
        <OpenInBrowser busy={busy !== null} retrying={busy === unavailable} onRetry={busy === null ? () => void run(unavailable) : null} />
      ) : noAccount !== null ? (
        <Step
          title="No Account for This Passkey"
          text="This passkey has no BitWindow account, which happens if setup did not finish. Sign in with another passkey or create a new one."
          busy={busy !== null}
          error={error}
          buttons={
            <>
              {button('Create a New Passkey', 'create')}
              {button('Sign In with Another Passkey', 'signIn', true)}
              {button('Use a Passkey from Another Device', 'otherDevice', true)}
              {removed ? (
                <p className="pt-1 text-center text-[14px] leading-[1.25] text-ink-2">
                  Asked your password manager to remove this passkey. It may take a moment to disappear.
                </p>
              ) : (
                noAccount.remove !== undefined && button('Remove This Passkey', 'remove', true)
              )}
            </>
          }
        />
      ) : noPasskey ? (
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
  const [unavailable, setUnavailable] = useState(false);
  const run = async (action: 'retry' | 'signIn') => {
    setBusy(action);
    setSignInError(null);
    try {
      if (action === 'retry') {
        await session.start();
      } else {
        await session.signInWithExistingPasskey();
      }
      setUnavailable(false);
    } catch (err) {
      if (err instanceof PasskeyUnavailable) {
        setUnavailable(true);
      } else {
        setUnavailable(false);
        setSignInError(errorText(err));
      }
    } finally {
      setBusy(null);
    }
  };
  if (unavailable) {
    return (
      <main className="flex h-dvh bg-canvas sm:px-6">
        <OpenInBrowser busy={busy !== null} retrying={busy === 'signIn'} onRetry={busy === null ? () => void run('signIn') : null} />
      </main>
    );
  }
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

/** Shown when the browser refused a passkey step with no prompt, as an in-app browser does. onRetry runs that step again. */
function OpenInBrowser({ busy, retrying, onRetry }: { busy: boolean; retrying: boolean; onRetry: (() => void) | null }) {
  const { copy, copied, error } = useCopy();
  return (
    <Step
      title="Open in Your Browser"
      text="This in-app browser does not support passkeys. Copy this link and open it in your default browser."
      busy={busy}
      error={error}
      buttons={
        <>
          <Button label={copied === null ? 'Copy Link' : 'Link Copied'} onClick={busy ? null : () => copy(window.location.href)} />
          <Button label="Try Again" secondary loading={retrying} onClick={onRetry} />
        </>
      }
    />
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
