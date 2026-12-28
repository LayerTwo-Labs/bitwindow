'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { ImportDescriptorStep } from '@/components/import-descriptor';
import { StepLayer } from '@/components/modern/layer';
import { Card, Row } from '@/components/modern/parts';
import { PasskeySignInRow } from '@/components/passkey-sign-in';
import { publicMode, walletActionInMode } from '@/lib/mode';

export const generateWalletPath = '/wallet/generate';
export const pasteSeedPath = '/wallet/paste-seed';

/** The ways to make the first wallet. */
export function NoWalletRows() {
  const router = useRouter();
  const [importing, setImporting] = useState(false);
  return (
    <>
      <h2 className="line-clamp-3 pb-2 text-[18px] leading-[1.25] font-medium">You Need a Wallet to Send and Receive</h2>
      <Row icon="plus" title="Generate Wallet" subtitle="New seed phrase" onClick={() => router.push(generateWalletPath)} />
      <Row icon="arrowDown" title="Paste Seed Phrase" subtitle="12 or 24 words" onClick={() => router.push(pasteSeedPath)} />
      {walletActionInMode('importDescriptor') && (
        <Row icon="fileText" title="Import Descriptor" subtitle="From another wallet" onClick={() => setImporting(true)} />
      )}
      {publicMode && <PasskeySignInRow />}
      {importing && (
        <StepLayer>
          <ImportDescriptorStep onClose={() => setImporting(false)} />
        </StepLayer>
      )}
    </>
  );
}

/** Shown while drivechaind has no wallet. */
export function NoWalletCard() {
  return (
    <div className="flex justify-center">
      <Card className="w-[480px] max-w-full">
        <NoWalletRows />
      </Card>
    </div>
  );
}
