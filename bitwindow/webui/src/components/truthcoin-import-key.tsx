'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { Dialog } from '@/components/dialog';
import { WarningAlert } from '@/components/explorer-parts';
import { errorText } from '@/components/l1-overview';
import { Button, copyText, DetailGroup, DetailLine, FieldLabel, InlineError, TextInput } from '@/components/ui';
import { WalletPasswordField, withWalletPassword } from '@/components/wallet-password';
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
export function ImportKeyDialog({ onClose }: { onClose: () => void }) {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const [key, setKey] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [address, setAddress] = useState<string | null>(null);
  const valid = keyPattern.test(key.trim());
  const submit = async () => {
    if (!valid) {
      return;
    }
    const options = withWalletPassword(password);
    setPassword('');
    setBusy(true);
    setError(null);
    try {
      const imported = (await client.importPrivateKey({ privateKey: key.trim() }, options)).address;
      setKey('');
      setAddress(imported);
      try {
        await client.refreshWallet({}, options);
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
      <Dialog
        title="Key imported"
        subtitle="The wallet now signs for this address. Its coins and Votecoin show after the next block."
        onClose={onClose}
        onSubmit={onClose}
        className="w-[480px]"
      >
        <DetailGroup>
          <DetailLine label="Address" value={<span className="font-mono break-all">{address}</span>} />
        </DetailGroup>
        <InlineError>{error}</InlineError>
        <div className="flex justify-end gap-2">
          <Button variant="secondary" onClick={() => void copyText(address)}>
            Copy address
          </Button>
          <Button onClick={onClose}>Done</Button>
        </div>
      </Dialog>
    );
  }
  return (
    <Dialog
      title="Import private key"
      subtitle="Add one raw key to this wallet, such as the key of a genesis Votecoin holder."
      onClose={onClose}
      onSubmit={() => void submit()}
      closable={!busy}
      className="w-[480px]"
    >
      <div>
        <FieldLabel htmlFor="truthcoin-private-key">Private key</FieldLabel>
        <TextInput
          id="truthcoin-private-key"
          type="password"
          autoComplete="off"
          placeholder="64 hex characters"
          value={key}
          onChange={(e) => {
            setKey(e.target.value);
            setError(null);
          }}
        />
      </div>
      <InlineError>{privateKeyProblem(key)}</InlineError>
      <WarningAlert>Your seed phrase does not back up this key. Keep the key itself safe. A wallet restored from the seed alone loses this address.</WarningAlert>
      <WalletPasswordField id="truthcoin-import-password" value={password} onChange={setPassword} readOnly={busy} />
      <InlineError>{error}</InlineError>
      <div className="flex justify-end gap-2">
        <Button variant="secondary" onClick={onClose} disabled={busy}>
          Cancel
        </Button>
        <Button type="submit" busy={busy} disabled={!valid}>
          Import key
        </Button>
      </div>
    </Dialog>
  );
}
