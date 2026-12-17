import type { Metadata } from 'next';
import { WalletBackupPage } from '@/components/wallet-backup';

export const metadata: Metadata = { title: 'Paste seed phrase · BitWindow' };

export default function Page() {
  return <WalletBackupPage mode="import" />;
}
