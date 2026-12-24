import type { Metadata } from 'next';
import { ConsolidatePage } from '@/components/consolidate';

export const metadata: Metadata = { title: 'Consolidate · BitWindow' };

export default function Page() {
  return <ConsolidatePage />;
}
