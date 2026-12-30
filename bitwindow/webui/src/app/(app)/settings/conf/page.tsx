import type { Metadata } from 'next';
import { ConfEditorPage } from '@/components/conf-editor';

export const metadata: Metadata = { title: 'Conf Configurator · BitWindow' };

export default function Page() {
  return <ConfEditorPage />;
}
