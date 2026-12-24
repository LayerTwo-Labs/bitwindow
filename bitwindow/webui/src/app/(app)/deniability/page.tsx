import type { Metadata } from 'next';
import { DeniabilityPage } from '@/components/deniability';

export const metadata: Metadata = { title: 'Deniability · BitWindow' };

export default function Page() {
  return <DeniabilityPage />;
}
