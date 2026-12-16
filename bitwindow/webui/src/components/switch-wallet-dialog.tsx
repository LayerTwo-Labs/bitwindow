'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useEffect, useRef, useState, type KeyboardEvent } from 'react';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { errorText } from '@/components/l1-overview';
import { Button, CloseButton, InlineError } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { useClient } from '@/lib/rpc';

const focusable = 'button:not([disabled]), input:not([disabled]), [href], [tabindex]:not([tabindex="-1"])';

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
  const dialog = useRef<HTMLFormElement>(null);

  useEffect(() => {
    const previous = document.activeElement as HTMLElement | null;
    return () => previous?.focus();
  }, []);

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

  const keyDown = (e: KeyboardEvent) => {
    if (e.key === 'Escape') {
      e.stopPropagation();
      onClose();
      return;
    }
    if (e.key !== 'Tab' || !dialog.current) {
      return;
    }
    const items = Array.from(dialog.current.querySelectorAll<HTMLElement>(focusable));
    const first = items[0];
    const last = items[items.length - 1];
    if (e.shiftKey && document.activeElement === first) {
      e.preventDefault();
      last.focus();
    } else if (!e.shiftKey && document.activeElement === last) {
      e.preventDefault();
      first.focus();
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-ink/30"
      onMouseDown={(e) => e.target === e.currentTarget && onClose()}
    >
      <form
        ref={dialog}
        role="dialog"
        aria-modal="true"
        aria-labelledby="switch-wallet-title"
        className="flex w-[560px] max-w-[calc(100vw-32px)] flex-col gap-4 rounded-card border border-line bg-surface p-[17px]"
        onKeyDown={keyDown}
        onSubmit={(e) => {
          e.preventDefault();
          void submit();
        }}
      >
        <div className="flex items-center gap-2">
          <h2 id="switch-wallet-title" className="min-w-0 flex-1 truncate text-[16px] font-semibold">
            Switch wallet
          </h2>
          <CloseButton onClick={onClose} />
        </div>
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
      </form>
    </div>
  );
}
