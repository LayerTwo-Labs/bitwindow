'use client';

import { type ReactNode, useRef, useState } from 'react';
import { CopyIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { Button, Card, copyText, cx, FieldLabel, InlineError, StatusChip, TextInput } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { useWallets } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';

const addressLabel = 'Enter a Drivechain address (e.g. n2wxQmfexkjwEPgdD6iJA7T7RtzkrnHxhFc)';

const messageArea =
  'w-full resize-none rounded-control bg-sunken px-4 py-[10px] text-[16px] text-ink outline-none placeholder:text-ink-2 focus:outline-2 focus:outline-offset-1 focus:outline-accent/60 sm:text-[14px]';

const tabs = [
  { id: 'sign', label: 'Sign Message' },
  { id: 'verify', label: 'Verify Message' },
] as const;

type TabId = (typeof tabs)[number]['id'];

/** Signs a message with an address of the active wallet, and checks a signed message. */
export function MessageSigner() {
  const [tab, setTab] = useState<TabId>('sign');
  const wallets = useWallets();
  const walletId = wallets.data ? wallets.data.activeWalletId || null : undefined;
  return (
    <div className="flex flex-col gap-3">
      <InlineError>{wallets.error ? errorText(wallets.error) : null}</InlineError>
      <div role="tablist" className="flex shrink-0 self-start rounded-card bg-sunken p-[3px]">
        {tabs.map((t) => (
          <button
            key={t.id}
            type="button"
            role="tab"
            aria-selected={t.id === tab}
            onClick={() => setTab(t.id)}
            className={cx(
              'flex h-[27px] items-center rounded-control px-3 text-[14px]',
              t.id === tab ? 'bg-surface font-semibold text-ink' : 'text-ink-2 hover:text-ink',
            )}
          >
            {t.label}
          </button>
        ))}
      </div>
      <div hidden={tab !== 'sign'}>
        <SignMessageTab walletId={walletId} />
      </div>
      <div hidden={tab !== 'verify'}>
        <VerifyMessageTab walletId={walletId} />
      </div>
    </div>
  );
}

function TabCard({ title, subtitle, children }: { title: string; subtitle: string; children: ReactNode }) {
  return (
    <Card className="flex shrink-0 flex-col gap-3 p-4">
      <div className="flex flex-col gap-0.5">
        <h2 className="text-[16px] font-semibold">{title}</h2>
        <p className="text-[13px] text-ink-2">{subtitle}</p>
      </div>
      {children}
    </Card>
  );
}

function AddressField({ id, value, onChange }: { id: string; value: string; onChange: (value: string) => void }) {
  return (
    <div>
      <FieldLabel htmlFor={id}>{addressLabel}</FieldLabel>
      <TextInput id={id} value={value} onChange={(e) => onChange(e.target.value)} />
    </div>
  );
}

function SignMessageTab({ walletId }: { walletId: string | null | undefined }) {
  const wallet = useBitwindowdClient(WalletService);
  const walletPassword = useWalletPassword('sign-message-password');
  const [address, setAddress] = useState('');
  const [message, setMessage] = useState('');
  const [signed, setSigned] = useState<{ address: string; message: string; signature: string } | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const latest = useRef({ address, message });
  latest.current = { address, message };

  const edit = (next: { address: string; message: string }) => {
    setAddress(next.address);
    setMessage(next.message);
    if (signed && (signed.address !== next.address || signed.message !== next.message)) {
      setSigned(null);
    }
  };

  const sign = async () => {
    if (walletId === undefined) {
      return;
    }
    setError(null);
    if (walletId === null) {
      setError('No active wallet');
      setSigned(null);
      return;
    }
    const sent = { address, message };
    setBusy(true);
    try {
      const res = await wallet.signMessage(
        { walletId, message: sent.message, address: sent.address.trim() },
        walletPassword.take(),
      );
      if (latest.current.address !== sent.address || latest.current.message !== sent.message) {
        return;
      }
      setSigned({ ...sent, signature: res.signature });
    } catch (err) {
      setError(errorText(err));
      setSigned(null);
    } finally {
      setBusy(false);
    }
  };

  const copySignature = async (signature: string) => {
    try {
      await copyText(signature);
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    }
  };

  const signature = signed?.signature ?? '';
  return (
    <TabCard
      title="Sign Message"
      subtitle="You can sign messages/agreements with your addresses to prove you can receive Drivechain coins sent to them. Be careful not to sign anything vague or random, as phishing attacks may try to trick you into signing your identity over to them. Only sign fully-detailed statements you agree to."
    >
      <AddressField id="sign-message-address" value={address} onChange={(v) => edit({ address: v, message })} />
      <textarea
        aria-label="Message"
        placeholder="Message"
        rows={5}
        spellCheck={false}
        value={message}
        onChange={(e) => edit({ address, message: e.target.value })}
        className={messageArea}
      />
      <TextInput
        aria-label="Signature"
        placeholder="Signature"
        readOnly
        value={signature}
        trailing={
          signature !== '' && (
            <button
              type="button"
              aria-label="Copy signature"
              title="Copy signature"
              className="-mr-2 flex h-9 w-9 shrink-0 items-center justify-center text-ink-2 hover:text-ink"
              onClick={() => void copySignature(signature)}
            >
              <CopyIcon size={14} />
            </button>
          )
        }
      />
      {walletPassword.field}
      <Button className="w-full" busy={busy} disabled={walletId === undefined} onClick={() => void sign()}>
        Sign Message
      </Button>
      <InlineError>{error}</InlineError>
    </TabCard>
  );
}

function VerifyMessageTab({ walletId }: { walletId: string | null | undefined }) {
  const wallet = useBitwindowdClient(WalletService);
  const [fields, setFields] = useState({ address: '', message: '', signature: '' });
  const [checked, setChecked] = useState<{ fields: typeof fields; valid: boolean } | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const latest = useRef(fields);
  latest.current = fields;

  const edit = (change: Partial<typeof fields>) => {
    const next = { ...fields, ...change };
    setFields(next);
    if (checked && !sameFields(checked.fields, next)) {
      setChecked(null);
    }
  };

  const verify = async () => {
    if (walletId === undefined) {
      return;
    }
    setError(null);
    if (walletId === null) {
      setError('No active wallet');
      setChecked(null);
      return;
    }
    const sent = fields;
    setBusy(true);
    try {
      const res = await wallet.verifyMessage({
        walletId,
        message: sent.message,
        signature: sent.signature,
        publicKey: sent.address.trim(),
      });
      if (!sameFields(latest.current, sent)) {
        return;
      }
      setChecked({ fields: sent, valid: res.valid });
    } catch (err) {
      setError(errorText(err));
      setChecked(null);
    } finally {
      setBusy(false);
    }
  };

  return (
    <TabCard
      title="Verify Message"
      subtitle="Enter the receiver's address, message (ensure you copy line breaks, spaces, tabs, etc. exactly) and signature below to verify the message. Be careful not to read more into the signature than what is in the signed message itself, to avoid being tricked by a man-in-the-middle attack. Note that this only proves the signing party receives with the address, it cannot prove sendership of any transaction!"
    >
      <AddressField id="verify-message-address" value={fields.address} onChange={(v) => edit({ address: v })} />
      <div>
        <FieldLabel htmlFor="verify-message-text">Message</FieldLabel>
        <textarea
          id="verify-message-text"
          rows={5}
          spellCheck={false}
          value={fields.message}
          onChange={(e) => edit({ message: e.target.value })}
          className={messageArea}
        />
      </div>
      <div>
        <FieldLabel htmlFor="verify-message-signature">Signature</FieldLabel>
        <TextInput
          id="verify-message-signature"
          value={fields.signature}
          onChange={(e) => edit({ signature: e.target.value })}
        />
      </div>
      <Button className="w-full" busy={busy} disabled={walletId === undefined} onClick={() => void verify()}>
        Verify Message
      </Button>
      {error ? (
        <InlineError>{error}</InlineError>
      ) : (
        checked && (
          <StatusChip
            tone={checked.valid ? 'success' : 'error'}
            label={checked.valid ? 'Message verified' : 'Invalid signature'}
          />
        )
      )}
    </TabCard>
  );
}

function sameFields(
  a: { address: string; message: string; signature: string },
  b: { address: string; message: string; signature: string },
): boolean {
  return a.address === b.address && a.message === b.message && a.signature === b.signature;
}
