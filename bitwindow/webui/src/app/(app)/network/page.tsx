import type { Metadata } from 'next';
import { Suspense } from 'react';
import { NetworkStatisticsPage } from '@/components/network';

export const metadata: Metadata = { title: 'Network Statistics · BitWindow' };

export default function Page() {
  return (
    <Suspense>
      <NetworkStatisticsPage />
    </Suspense>
  );
}
