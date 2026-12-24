import type { Metadata } from 'next';
import { MultisigLoungePage } from '@/components/multisig-lounge';

export const metadata: Metadata = { title: 'Multisig Lounge · BitWindow' };

export default function Page() {
  return <MultisigLoungePage />;
}
