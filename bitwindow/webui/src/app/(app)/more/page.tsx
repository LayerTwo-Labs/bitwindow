import type { Metadata } from 'next';
import { MorePage } from '@/components/more';

export const metadata: Metadata = { title: 'More · BitWindow' };

export default function Page() {
  return <MorePage />;
}
