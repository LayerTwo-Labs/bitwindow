import type { Metadata } from 'next';
import { ChainMerchantsPage } from '@/components/merchants';

export const metadata: Metadata = { title: 'Chain Merchants · BitWindow' };

export default function Page() {
  return <ChainMerchantsPage />;
}
