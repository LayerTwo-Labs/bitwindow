import type { Metadata } from 'next';
import { ChainPage } from '@/components/chain';

export const metadata: Metadata = { title: 'Sidechain · BitWindow' };

export default function Page() {
  return <ChainPage />;
}
