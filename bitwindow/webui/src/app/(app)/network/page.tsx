import type { Metadata } from 'next';
import { NetworkStatisticsPage } from '@/components/network';

export const metadata: Metadata = { title: 'Network Statistics · BitWindow' };

export default function Page() {
  return <NetworkStatisticsPage />;
}
