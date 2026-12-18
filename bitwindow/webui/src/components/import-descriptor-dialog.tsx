'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { FileButton } from '@/components/multisig-dialogs';
import { Button, FieldLabel, InlineError, cx } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { useNodeMode, useWalletStatus, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { defaultProvider, descriptorInputError, importDescriptor, importMultisigConfig } from '@/lib/wallet-create';

export const descriptorArea =
  'w-full resize-none rounded-control bg-sunken px-4 py-[10px] font-mono text-[16px] break-all text-ink outline-none placeholder:text-ink-2 focus:outline-2 focus:outline-offset-1 focus:outline-accent/60 sm:text-[13px]';

/** Makes a wallet from an output descriptor or a multisig config file. It closes when the wallet exists. */
export function ImportDescriptorDialog({ initial = '', onClose }: { initial?: string; onClose: () => void }) {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const status = useWalletStatus();
  const wallets = useWallets();
  const nodeMode = useNodeMode();
  const walletPassword = useWalletPassword('import-descriptor-password');
  const [descriptor, setDescriptor] = useState(initial);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const needsPassword = status.data?.state !== WalletState.NO_WALLET;

  const run = async (make: (opts: Parameters<typeof importDescriptor>[2]) => Promise<unknown>) => {
    const callOptions = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      await make({
        taken: (wallets.data?.wallets ?? []).map((w) => w.name),
        provider: defaultProvider(nodeMode.data?.mode),
        callOptions,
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
    <Dialog
      title="Import descriptor"
      subtitle="Paste an output descriptor. A descriptor with private keys can spend. One with public keys only watches."
      closable={!busy}
      onClose={onClose}
      onSubmit={submit}
    >
      <div>
        <div className="mb-2 flex items-center justify-between gap-2">
          <FieldLabel htmlFor="import-descriptor">Descriptor</FieldLabel>
          <FileButton
            label="Import file"
            accept=".txt,.json,.conf"
            variant="ghost"
            className="h-7 px-2 text-[12px]"
            disabled={busy}
            onFile={(file) => void run((opts) => importMultisigConfig(wallet, file.text, opts))}
          />
        </div>
        <textarea
          id="import-descriptor"
          rows={4}
          spellCheck={false}
          autoComplete="off"
          placeholder="wpkh([d34db33f/84'/0'/0']xpub6CUGRUo.../0/*)"
          value={descriptor}
          readOnly={busy}
          onChange={(e) => {
            setDescriptor(e.target.value);
            setError(null);
          }}
          className={cx(descriptorArea, 'min-h-[84px]')}
        />
      </div>
      {needsPassword && walletPassword.field}
      <InlineError>{error}</InlineError>
      <Button type="submit" busy={busy} disabled={descriptor.trim() === ''} className="w-full">
        Import
      </Button>
    </Dialog>
  );
}
