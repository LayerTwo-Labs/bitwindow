import type { Metadata } from 'next';
import { TimestampsPage } from '@/components/timestamps';

export const metadata: Metadata = { title: 'Timestamps · BitWindow' };

export default function Page() {
  return <TimestampsPage />;
}
