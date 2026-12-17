import type { Metadata } from 'next';
import { UtxosPage } from '@/components/utxos';

export const metadata: Metadata = { title: 'UTXOs · BitWindow' };

export default function Page() {
  return <UtxosPage />;
}
