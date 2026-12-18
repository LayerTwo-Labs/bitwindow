import type { Metadata } from 'next';
import { Suspense } from 'react';
import { TimestampsPage } from '@/components/timestamps';

export const metadata: Metadata = { title: 'Timestamps · BitWindow' };

export default function Page() {
  return (
    <Suspense>
      <TimestampsPage />
    </Suspense>
  );
}
