import type { Metadata } from 'next';
import { HdWalletPage } from '@/components/hd-wallet';

export const metadata: Metadata = { title: 'HD Wallet Explorer · BitWindow' };

export default function Page() {
  return <HdWalletPage />;
}
