import type { Metadata } from 'next';
import { Learn } from '@/components/learn';
import { loadArticleGroups } from '@/lib/learn-files';

export const metadata: Metadata = { title: 'Learn · BitWindow' };

export default function Page() {
  return <Learn groups={loadArticleGroups()} />;
}
