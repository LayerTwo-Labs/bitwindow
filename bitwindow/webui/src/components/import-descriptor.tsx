'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Field } from '@/components/modern/field';
import { FileRow } from '@/components/modern/file-row';
import { Button } from '@/components/modern/parts';
import { Step } from '@/components/modern/step';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useNodeMode, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { defaultProvider, descriptorInputError, importDescriptor, importMultisigConfig } from '@/lib/wallet-create';

/** Makes a wallet from an output descriptor or a multisig config file. It closes when the wallet exists. */
export function ImportDescriptorStep({ initial = '', onClose }: { initial?: string; onClose: () => void }) {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const wallets = useWallets();
  const nodeMode = useNodeMode();
  const [descriptor, setDescriptor] = useState(initial);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const run = async (make: (opts: Parameters<typeof importDescriptor>[2]) => Promise<unknown>) => {
    setBusy(true);
    setError(null);
    try {
      await make({
        taken: (wallets.data?.wallets ?? []).map((w) => w.name),
        provider: defaultProvider(nodeMode.data?.mode),
      });
    } catch (err) {
      setBusy(false);
      setError(errorText(err));
      return;
    }
    onClose();
    await queryClient.invalidateQueries();
  };

  const submit = () => {
    const err = descriptorInputError(descriptor);
    if (err) {
      setError(err);
      return;
    }
    void run((opts) => importDescriptor(wallet, descriptor, opts));
  };

  return (
    <Step
      title="Import Descriptor"
      text="A descriptor with private keys can spend. One with public keys only watches."
      onBack={onClose}
      busy={busy}
      error={error}
      buttons={
        <Button label="Import" loading={busy} onClick={descriptor.trim() === '' || !wallets.data ? null : submit} />
      }
    >
      <Field
        label="Descriptor"
        placeholder="wpkh([d34db33f/84'/0'/0']xpub6CUGRUo.../0/*)"
        lines={4}
        value={descriptor}
        onChange={(next) => {
          setDescriptor(next);
          setError(null);
        }}
      />
      <div className="h-2" />
      <FileRow
        icon="fileText"
        title="Import File"
        subtitle="A .txt, .json or .conf file"
        accept=".txt,.json,.conf"
        disabled={busy}
        onFile={(file) => void run((opts) => importMultisigConfig(wallet, file.text, opts))}
        onError={setError}
      />
    </Step>
  );
}
