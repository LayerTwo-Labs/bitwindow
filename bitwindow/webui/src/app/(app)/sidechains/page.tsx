import type { Metadata } from 'next';
import { SidechainsPage } from '@/components/sidechains';

export const metadata: Metadata = { title: 'Sidechains · BitWindow' };

export default function Page() {
  return <SidechainsPage />;
}
