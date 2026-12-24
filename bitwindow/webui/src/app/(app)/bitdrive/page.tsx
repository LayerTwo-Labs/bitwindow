import type { Metadata } from 'next';
import { BitDrivePage } from '@/components/bitdrive';

export const metadata: Metadata = { title: 'BitDrive · BitWindow' };

export default function Page() {
  return <BitDrivePage />;
}
