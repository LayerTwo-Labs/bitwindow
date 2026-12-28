import type { Metadata } from 'next';
import { Suspense } from 'react';
import { SidechainsPage } from '@/components/sidechains';

export const metadata: Metadata = { title: 'Sidechains · BitWindow' };

export default function Page() {
  return (
    <Suspense>
      <SidechainsPage />
    </Suspense>
  );
}
