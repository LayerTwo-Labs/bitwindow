import type { Metadata } from 'next';
import { ChainMerchants } from '@/components/merchants';

export const metadata: Metadata = { title: 'Chain Merchants · BitWindow' };

export default function Page() {
  return <ChainMerchants />;
}
