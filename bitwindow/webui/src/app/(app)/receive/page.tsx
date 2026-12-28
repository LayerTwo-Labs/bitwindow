import type { Metadata } from 'next';
import { ReceivePage } from '@/components/receive';

export const metadata: Metadata = { title: 'Receive · BitWindow' };

export default function Page() {
  return <ReceivePage />;
}
