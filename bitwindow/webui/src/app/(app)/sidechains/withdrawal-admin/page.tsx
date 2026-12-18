import type { Metadata } from 'next';
import { Suspense } from 'react';
import { WithdrawalAdminPage } from '@/components/withdrawal-admin';

export const metadata: Metadata = { title: 'Sidechain Withdrawal Admin · BitWindow' };

export default function Page() {
  return (
    <Suspense>
      <WithdrawalAdminPage />
    </Suspense>
  );
}
