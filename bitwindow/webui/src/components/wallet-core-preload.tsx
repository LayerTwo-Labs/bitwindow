'use client';

import { useEffect } from 'react';
import { loadWalletCore } from '@/lib/wallet-core';

/** Starts the wallet core load at app start, so the first QR code shows at once. */
export function WalletCorePreload(): null {
  useEffect(() => {
    // A failed load resets, and the next caller of loadWalletCore gets the error.
    loadWalletCore().catch(() => {});
  }, []);
  return null;
}
