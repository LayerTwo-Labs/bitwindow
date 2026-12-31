'use client';

import { timestampDate } from '@bufbuild/protobuf/wkt';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { ConfirmPanel } from '@/components/modern/ask';
import { Field, Fields } from '@/components/modern/field';
import { Panel } from '@/components/modern/page';
import { Button, CardError, FormError, GroupTitle, Row, ValueRow } from '@/components/modern/parts';
import { useSettingsAsk } from '@/components/settings';
import type { Passkey } from '@/gen/web/v1/passkey_pb';
import { formatDate } from '@/lib/format';
import { usePublicSession, useSignedIn } from '@/lib/rpc';
import { lastPasskeyReason, passkeySubtitle } from '@/lib/settings';

const passkeysKey = ['passkeys'] as const;

/** The passkeys of the signed-in account. */
export function usePasskeys() {
  const session = usePublicSession();
  const signedIn = useSignedIn();
  return useQuery({ queryKey: passkeysKey, queryFn: () => session.vault().listPasskeys(), enabled: signedIn });
}

const added = (passkey: Passkey) => (passkey.createdAt ? timestampDate(passkey.createdAt) : new Date(0));

function AddPasskeyPanel({ onClose }: { onClose: () => void }) {
  const session = usePublicSession();
  const queryClient = useQueryClient();
  const [name, setName] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const submit = async () => {
    const next = name.trim();
    if (next === '' || busy) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await session.vault().addPasskey(next);
    } catch (err) {
      setBusy(false);
      setError(errorText(err));
      return;
    }
    await queryClient.invalidateQueries({ queryKey: passkeysKey });
    onClose();
  };
  return (
    <Panel
      title="Add passkey"
      onClose={onClose}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <Button label="Add passkey" loading={busy} onClick={name.trim() === '' ? null : () => void submit()} />
        </>
      }
    >
      <Fields>
        <Field label="Name" placeholder="Work laptop" autoFocus value={name} onChange={setName} onSubmit={() => void submit()} />
        <p className="text-[16px] leading-[1.25]">
          Your browser will verify your current passkey first, then create the new passkey on this device, a phone, or a
          security key.
        </p>
      </Fields>
    </Panel>
  );
}

function RemovePasskeyPanel({ passkey, onClose, onDone }: { passkey: Passkey; onClose: () => void; onDone: () => void }) {
  const session = usePublicSession();
  const queryClient = useQueryClient();
  return (
    <ConfirmPanel
      title={`Remove ${passkey.credentialName}?`}
      text="This passkey will no longer open the wallet. Other passkeys will still work. Your browser will ask for a passkey to confirm."
      action="Remove passkey"
      destructive
      onClose={onClose}
      onConfirm={async () => {
        await session.deletePasskey(passkey.credentialId);
        if (passkey.current) {
          queryClient.clear();
          return;
        }
        await queryClient.invalidateQueries({ queryKey: passkeysKey });
      }}
      onDone={onDone}
    />
  );
}

function PasskeyPanel({ passkey, last, onClose }: { passkey: Passkey; last: boolean; onClose: () => void }) {
  const ask = useSettingsAsk();
  const back = () => ask.ask(<PasskeyPanel passkey={passkey} last={last} onClose={onClose} />);
  return (
    <Panel title={passkey.credentialName} onClose={onClose}>
      <ValueRow label="Added" value={formatDate(added(passkey))} />
      <Row
        icon="trash"
        title="Remove passkey"
        subtitle={last ? lastPasskeyReason : undefined}
        onClick={last ? null : () => ask.ask(<RemovePasskeyPanel passkey={passkey} onClose={back} onDone={onClose} />)}
      />
    </Panel>
  );
}

/** The passkeys that open the account, and a row to add one. */
export function SettingsPasskeys() {
  const ask = useSettingsAsk();
  const passkeys = usePasskeys();
  const list = passkeys.data ?? [];
  return (
    <div className="flex flex-col">
      <GroupTitle>Saved passkeys</GroupTitle>
      <CardError error={passkeys.error ? errorText(passkeys.error) : null} />
      {list.map((p) => (
        <Row
          key={p.credentialId.join(',')}
          icon="key"
          title={p.credentialName}
          subtitle={passkeySubtitle(added(p), p.current)}
          onClick={() => ask.ask(<PasskeyPanel passkey={p} last={list.length === 1} onClose={ask.close} />)}
        />
      ))}
      <Row icon="plus" title="Add passkey" onClick={() => ask.ask(<AddPasskeyPanel onClose={ask.close} />)} />
    </div>
  );
}
