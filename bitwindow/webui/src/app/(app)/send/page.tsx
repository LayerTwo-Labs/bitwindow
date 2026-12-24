import type { Metadata } from 'next';
import { Suspense } from 'react';
import { SendPage } from '@/components/send';

export const metadata: Metadata = { title: 'Send · BitWindow' };

export default function Page() {
  return (
    <Suspense>
      <SendPage />
    </Suspense>
  );
}
