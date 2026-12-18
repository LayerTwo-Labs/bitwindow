import type { Metadata } from 'next';
import { ConsolePage } from '@/components/console';

export const metadata: Metadata = { title: 'Console · BitWindow' };

export default function Page() {
  return <ConsolePage />;
}
