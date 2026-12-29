'use client';

import { type ReactNode, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { copyIcon, copyLabel, useCopy } from '@/components/modern/copy';
import { Field, FieldButton, Fields } from '@/components/modern/field';
import { Panel, useBack } from '@/components/modern/page';
import { Button, FactRow, FormError, Note, PillTabs } from '@/components/modern/parts';
import { MorePage } from '@/components/more';
import { cx } from '@/components/ui';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { useWallets } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';
import { useWallet } from '@/lib/wallet-hooks';

const tabs = [
  { id: 'sign', label: 'Sign' },
  { id: 'verify', label: 'Verify' },
] as const;

type TabId = (typeof tabs)[number]['id'];

/** The panel that signs a message with an address of the active wallet, and checks a signed message. Each form keeps its text. */
export function MessageSignerPanel({ onClose }: { onClose: () => void }) {
  const [tab, setTab] = useState<TabId>('sign');
  const pills = <PillTabs tabs={tabs} selected={tab} onChange={setTab} />;
  return (
    <>
      <div hidden={tab !== 'sign'} className={cx(tab === 'sign' && 'contents')}>
        <SignForm tabs={pills} onClose={onClose} />
      </div>
      <div hidden={tab !== 'verify'} className={cx(tab === 'verify' && 'contents')}>
        <VerifyForm tabs={pills} onClose={onClose} />
      </div>
    </>
  );
}

function Footer({ error, label, busy, onClick }: { error: string | null; label: string; busy: boolean; onClick: (() => void) | null }) {
  return (
    <div className="flex flex-col">
      <FormError error={error} />
      <Button label={label} loading={busy} onClick={busy ? null : onClick} />
    </div>
  );
}

function SignForm({ tabs, onClose }: { tabs: ReactNode; onClose: () => void }) {
  const { wallet, error: walletError } = useWallet();
  const [address, setAddress] = useState('');
  const [message, setMessage] = useState('');
  const [signed, setSigned] = useState<{ address: string; message: string; signature: string } | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const { copy, error: copyError, copied } = useCopy();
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
    if (!wallet) {
      return;
    }
    setError(null);
    const sent = { address, message };
    setBusy(true);
    try {
      const signature = await wallet.signMessage('l1', sent.address, sent.message);
      if (latest.current.address !== sent.address || latest.current.message !== sent.message) {
        return;
      }
      setSigned({ ...sent, signature });
    } catch (err) {
      setError(errorText(err));
      setSigned(null);
    } finally {
      setBusy(false);
    }
  };

  const signature = signed?.signature ?? '';
  return (
    <Panel
      title="Sign Message"
      onClose={onClose}
      footer={
        <Footer
          error={error ?? copyError ?? (walletError ? errorText(walletError) : null)}
          label="Sign Message"
          busy={busy}
          onClick={wallet ? () => void sign() : null}
        />
      }
    >
      <div className="pb-3">{tabs}</div>
      <Fields>
        <Field label="Address" value={address} onChange={(v) => edit({ address: v, message })} />
        <Field label="Message" value={message} onChange={(v) => edit({ address, message: v })} lines={4} />
        <Note>Do not sign a message that is vague or random.</Note>
        <Field
          label="Signature"
          value={signature}
          onChange={() => {}}
          readOnly
          trailing={
            <FieldButton
              icon={copyIcon(copied === signature)}
              label={copyLabel(copied === signature, 'Copy signature')}
              onClick={signature === '' ? null : () => copy(signature)}
            />
          }
        />
      </Fields>
    </Panel>
  );
}

type VerifyFields = { address: string; message: string; signature: string };

function VerifyForm({ tabs, onClose }: { tabs: ReactNode; onClose: () => void }) {
  const client = useBitwindowdClient(WalletService);
  const wallets = useWallets();
  const walletId = wallets.data ? wallets.data.activeWalletId || null : undefined;
  const [fields, setFields] = useState<VerifyFields>({ address: '', message: '', signature: '' });
  const [checked, setChecked] = useState<{ fields: VerifyFields; valid: boolean } | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const latest = useRef(fields);
  latest.current = fields;

  const edit = (change: Partial<VerifyFields>) => {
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
      const res = await client.verifyMessage({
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
    <Panel
      title="Verify Message"
      onClose={onClose}
      footer={
        <Footer
          error={error ?? (wallets.error ? errorText(wallets.error) : null)}
          label="Verify Message"
          busy={busy}
          onClick={walletId === undefined ? null : () => void verify()}
        />
      }
    >
      <div className="pb-3">{tabs}</div>
      <Fields>
        <Field label="Address" value={fields.address} onChange={(v) => edit({ address: v })} />
        <Field label="Message" value={fields.message} onChange={(v) => edit({ message: v })} lines={4} />
        <Field label="Signature" value={fields.signature} onChange={(v) => edit({ signature: v })} />
        {checked && (
          <FactRow icon={checked.valid ? 'check' : 'x'} title={checked.valid ? 'Message verified' : 'Invalid signature'} />
        )}
      </Fields>
    </Panel>
  );
}

function sameFields(a: VerifyFields, b: VerifyFields): boolean {
  return a.address === b.address && a.message === b.message && a.signature === b.signature;
}

/** More, with the message signer beside it. A phone shows it over the whole screen. */
export function MessageSignerPage() {
  const back = useBack();
  return <MorePage panel={<MessageSignerPanel onClose={back} />} phonePage />;
}
