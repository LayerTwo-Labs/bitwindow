import type { Metadata } from 'next';
import { PricePage } from '@/components/price-page';

export const metadata: Metadata = { title: 'eCash (ECX) · BitWindow' };

export default function Page() {
  return <PricePage />;
}
