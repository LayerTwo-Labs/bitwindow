import type { Metadata } from 'next';
import { Suspense } from 'react';
import { BlockExplorer } from '@/components/block-explorer';

export const metadata: Metadata = { title: 'Block Explorer · BitWindow' };

export default function Page() {
  return (
    <Suspense>
      <BlockExplorer className="flex-1" />
    </Suspense>
  );
}
