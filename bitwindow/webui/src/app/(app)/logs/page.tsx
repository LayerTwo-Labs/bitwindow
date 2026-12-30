import type { Metadata } from 'next';
import { LogsPage } from '@/components/logs';

export const metadata: Metadata = { title: 'Logs · BitWindow' };

export default function Page() {
  return <LogsPage />;
}
