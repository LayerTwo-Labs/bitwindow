import type { Metadata } from 'next';
import { MessageSignerPage } from '@/components/message-signer';

export const metadata: Metadata = { title: 'Message Signer · BitWindow' };

export default function Page() {
  return <MessageSignerPage />;
}
