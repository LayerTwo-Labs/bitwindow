import type { Metadata } from 'next';
import { WalletBackupPage } from '@/components/wallet-backup';

export const metadata: Metadata = { title: 'Generate wallet · BitWindow' };

export default function Page() {
  return <WalletBackupPage mode="generate" />;
}
