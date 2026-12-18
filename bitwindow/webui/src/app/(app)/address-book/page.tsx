import type { Metadata } from 'next';
import { AddressBookPage } from '@/components/address-book';

export const metadata: Metadata = { title: 'Address Book · BitWindow' };

export default function Page() {
  return <AddressBookPage />;
}
