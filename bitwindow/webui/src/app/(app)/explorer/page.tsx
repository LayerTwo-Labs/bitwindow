import type { Metadata } from 'next';
import { BlockExplorer } from '@/components/block-explorer';

export const metadata: Metadata = { title: 'Block Explorer · BitWindow' };

export default function Page() {
  return <BlockExplorer />;
}
