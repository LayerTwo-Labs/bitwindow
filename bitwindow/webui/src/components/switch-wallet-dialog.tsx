'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { Button, InlineError } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { useClient } from '@/lib/rpc';

/** Asks for the wallet password before the switch to another wallet. */
export function SwitchWalletDialog({
  from,
  to,
  onClose,
}: {
  from: string;
  to: { id: string; name: string };
  onClose: () => void;
}) {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const walletPassword = useWalletPassword('switch-password', true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const submit = async () => {
    const passwordOptions = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      await wallet.switchWallet({ walletId: to.id }, passwordOptions);
      onClose();
      await queryClient.invalidateQueries();
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Dialog title="Switch wallet" onClose={onClose} onSubmit={() => void submit()}>
      <p className="text-[14px] leading-5 text-ink-2">
        BitWindow uses the wallet {to.name} for all balances, sends and deposits.
      </p>
      <div className="grid grid-cols-[180px_minmax(0,1fr)] gap-y-[13px] rounded-control bg-sunken px-3 py-[13px] text-[13px] leading-4">
        <span className="text-ink-2">From</span>
        <span className="truncate">{from}</span>
        <span className="text-ink-2">To</span>
        <span className="truncate">{to.name}</span>
      </div>
      <div className="flex flex-col gap-2">
        {walletPassword.field}
        <InlineError>{error}</InlineError>
      </div>
      <Button type="submit" busy={busy} className="h-[52px] w-full rounded-full text-[16px]">
        Switch wallet
      </Button>
    </Dialog>
  );
}
