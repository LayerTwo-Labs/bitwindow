import type { Metadata } from 'next';
import { MiningPage } from '@/components/mining';

export const metadata: Metadata = { title: 'Mining · BitWindow' };

export default function Page() {
  return <MiningPage />;
}
