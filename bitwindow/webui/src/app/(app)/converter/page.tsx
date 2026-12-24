import type { Metadata } from 'next';
import { Converter } from '@/components/converter';

export const metadata: Metadata = { title: 'Converter · BitWindow' };

export default function Page() {
  return <Converter />;
}
