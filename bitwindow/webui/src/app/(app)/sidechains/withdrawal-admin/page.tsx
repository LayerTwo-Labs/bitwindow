import type { Metadata } from 'next';
import { WithdrawalAdminPage } from '@/components/withdrawal-admin';

export const metadata: Metadata = { title: 'Sidechain Withdrawal Admin · BitWindow' };

export default function Page() {
  return <WithdrawalAdminPage />;
}
