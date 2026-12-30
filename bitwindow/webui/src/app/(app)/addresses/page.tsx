import type { Metadata } from 'next';
import { AddressesPage } from '@/components/receive';

export const metadata: Metadata = { title: 'Addresses · BitWindow' };

export default function Page() {
  return <AddressesPage />;
}
