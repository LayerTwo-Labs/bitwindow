import type { Metadata } from 'next';
import { ChecksPage } from '@/components/checks';

export const metadata: Metadata = { title: 'Checks · BitWindow' };

export default function Page() {
  return <ChecksPage />;
}
