import type { Metadata } from 'next';
import { SendPage } from '@/components/send';

export const metadata: Metadata = { title: 'Send · BitWindow' };

export default function Page() {
  return <SendPage />;
}
