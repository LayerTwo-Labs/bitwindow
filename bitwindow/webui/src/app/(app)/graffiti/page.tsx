import type { Metadata } from 'next';
import { GraffitiPage } from '@/components/graffiti';

export const metadata: Metadata = { title: 'OP_RETURN Graffiti · BitWindow' };

export default function Page() {
  return <GraffitiPage />;
}
