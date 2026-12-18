'use client';

import Link from 'next/link';
import { useState } from 'react';
import { ImportDescriptorDialog } from '@/components/import-descriptor-dialog';
import { Card, cx } from '@/components/ui';

export const generateWalletPath = '/wallet/generate';
export const pasteSeedPath = '/wallet/paste-seed';

const action = 'flex h-10 w-full items-center justify-center rounded-control text-[14px] font-semibold';

/** Shown while drivechaind has no wallet. */
export function NoWalletCard() {
  const [importing, setImporting] = useState(false);
  return (
    <div className="flex justify-center py-4 sm:py-8">
      <Card className="flex w-[560px] max-w-full flex-col items-center gap-4 p-4 text-center sm:p-8">
        <h1 className="text-[18px] font-semibold sm:text-[20px]">You need a wallet to send and receive</h1>
        <p className="text-[13px] text-ink-2">
          Make a new wallet, or restore one from its seed phrase or a descriptor.
        </p>
        <Link href={generateWalletPath} className={cx(action, 'bg-accent text-surface hover:bg-accent/90')}>
          Generate wallet
        </Link>
        <Link href={pasteSeedPath} className={cx(action, 'bg-sunken text-ink hover:bg-sunken/90')}>
          Paste seed phrase
        </Link>
        <button
          type="button"
          onClick={() => setImporting(true)}
          className={cx(action, 'bg-sunken text-ink hover:bg-sunken/90')}
        >
          Import descriptor
        </button>
      </Card>
      {importing && <ImportDescriptorDialog onClose={() => setImporting(false)} />}
    </div>
  );
}
