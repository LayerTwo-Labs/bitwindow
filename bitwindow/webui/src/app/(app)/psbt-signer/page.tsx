import type { Metadata } from 'next';
import { PsbtSignerPage } from '@/components/psbt-signer';

export const metadata: Metadata = { title: 'PSBT Signer · BitWindow' };

export default function Page() {
  return <PsbtSignerPage />;
}
