import type { Metadata } from 'next';
import { CreateWalletPage } from '@/components/create-wallet';

export const metadata: Metadata = { title: 'Create new wallet · BitWindow' };

export default function Page() {
  return <CreateWalletPage />;
}
