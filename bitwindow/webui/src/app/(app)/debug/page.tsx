import type { Metadata } from 'next';
import { Suspense } from 'react';
import { DebugWindowPage } from '@/components/debug-window';

export const metadata: Metadata = { title: 'Debug Window · BitWindow' };

export default function Page() {
  return (
    <Suspense>
      <DebugWindowPage />
    </Suspense>
  );
}
