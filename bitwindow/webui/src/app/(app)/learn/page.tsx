import type { Metadata } from 'next';
import { Suspense } from 'react';
import { Learn } from '@/components/learn';
import { loadArticleGroups } from '@/lib/learn-files';

export const metadata: Metadata = { title: 'Learn · BitWindow' };

export default function Page() {
  return (
    <Suspense>
      <Learn groups={loadArticleGroups()} />
    </Suspense>
  );
}
