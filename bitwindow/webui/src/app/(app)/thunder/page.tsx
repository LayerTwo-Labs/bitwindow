import type { Metadata } from 'next';
import { ThunderOverview } from '@/components/thunder';

export const metadata: Metadata = { title: 'Thunder · BitWindow' };

export default function Page() {
  return <ThunderOverview />;
}
