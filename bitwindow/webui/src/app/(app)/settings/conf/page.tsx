import type { Metadata } from 'next';
import { Suspense } from 'react';
import { ConfEditorPage } from '@/components/conf-editor';

export const metadata: Metadata = { title: 'Conf Configurator · BitWindow' };

export default function Page() {
  return (
    <Suspense>
      <ConfEditorPage />
    </Suspense>
  );
}
