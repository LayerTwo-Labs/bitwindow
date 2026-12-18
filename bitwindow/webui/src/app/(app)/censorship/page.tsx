import type { Metadata } from 'next';
import { CensorshipPage } from '@/components/censorship';

export const metadata: Metadata = { title: 'Transaction Censorship · BitWindow' };

export default function Page() {
  return <CensorshipPage />;
}
