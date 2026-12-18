import type { Metadata } from 'next';
import { HashCalculator } from '@/components/hash-calculator';

export const metadata: Metadata = { title: 'Hash Calculator · BitWindow' };

export default function Page() {
  return <HashCalculator />;
}
