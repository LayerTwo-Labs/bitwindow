import type { Metadata } from 'next';
import { PoolsPage } from '@/components/pools';

export const metadata: Metadata = { title: 'Pools · BitWindow' };

export default function Page() {
  return <PoolsPage />;
}
