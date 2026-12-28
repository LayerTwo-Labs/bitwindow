import type { Metadata } from 'next';
import { Suspense } from 'react';
import { ReceivePage } from '@/components/receive';

export const metadata: Metadata = { title: 'Receive · BitWindow' };

export default function Page() {
  return (
    <Suspense>
      <ReceivePage />
    </Suspense>
  );
}
