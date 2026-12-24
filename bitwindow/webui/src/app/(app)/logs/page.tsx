import type { Metadata } from 'next';
import { Suspense } from 'react';
import { LogsPage } from '@/components/logs';

export const metadata: Metadata = { title: 'Logs · BitWindow' };

export default function Page() {
  return (
    <Suspense>
      <LogsPage />
    </Suspense>
  );
}
