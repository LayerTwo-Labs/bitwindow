'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { PasswordField } from '@/components/modern/field';
import { Panel } from '@/components/modern/page';
import { Button, CardError, Done, FormError, ValueRow } from '@/components/modern/parts';
import { GreyText } from '@/components/modern/trade';
import { copyText } from '@/components/ui';
import { shortId } from '@/lib/format';
import { truthcoinKey, useTruthcoin } from '@/lib/truthcoin-queries';

const keyPattern = /^[0-9a-fA-F]{64}$/;

/** Why the text is no private key, or null when it is one or empty. */
export function privateKeyProblem(text: string): string | null {
  const key = text.trim();
  if (key === '') {
    return null;
  }
  if (!/^[0-9a-fA-F]*$/.test(key)) {
    return 'A key holds only the characters 0-9 and a-f.';
  }
  if (key.length !== 64) {
    return `A key is 64 characters long. This one is ${key.length}.`;
  }
  return null;
}

/** Imports one raw private key into the wallet, and shows its address. */
export function ImportKeyPanel({ onClose }: { onClose: () => void }) {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const [key, setKey] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [address, setAddress] = useState<string | null>(null);
  const valid = keyPattern.test(key.trim());
  const submit = async () => {
    setBusy(true);
    setError(null);
    try {
      const imported = (await client.importPrivateKey({ privateKey: key.trim() })).address;
      setKey('');
      setAddress(imported);
      try {
        await client.refreshWallet({});
      } catch (err) {
        setError(`Failed to refresh the wallet: ${errorText(err)}`);
      }
      await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
    } catch (err) {
      setError(`The node refused the key: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };
  if (address) {
    return (
      <Panel title="" onClose={onClose} footer={<Button label="Done" onClick={onClose} />}>
        <Done title="Key Imported" address={address}>
          <GreyText>The wallet now signs for this address. Its coins and Votecoin show after the next block.</GreyText>
          <ValueRow label="Address" value={shortId(address)} title={address} onClick={() => void copyText(address)} />
          <CardError error={error} />
        </Done>
      </Panel>
    );
  }
  return (
    <Panel
      title="Import Private Key"
      onClose={onClose}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <Button label="Import Key" loading={busy} onClick={valid ? () => void submit() : null} />
        </>
      }
    >
      <GreyText>Add one raw key to this wallet, such as the key of a genesis Votecoin holder.</GreyText>
      <div className="pt-2">
        <PasswordField
          label="Private Key"
          placeholder="64 hex characters"
          autoComplete="off"
          value={key}
          error={privateKeyProblem(key)}
          onChange={(text) => {
            setKey(text);
            setError(null);
          }}
        />
      </div>
      <p className="line-clamp-3 pt-4 text-[16px] leading-[1.25] font-medium">Your Seed Phrase Does Not Back Up This Key</p>
      <GreyText>Keep the key itself safe. A wallet restored from the seed alone loses this address.</GreyText>
    </Panel>
  );
}
