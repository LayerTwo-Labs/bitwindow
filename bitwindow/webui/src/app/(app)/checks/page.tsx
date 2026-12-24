import type { Metadata } from 'next';
import { Suspense } from 'react';
import { ChecksPage } from '@/components/checks';

export const metadata: Metadata = { title: 'Checks · BitWindow' };

export default function Page() {
  return (
    <Suspense>
      <ChecksPage />
    </Suspense>
  );
}
