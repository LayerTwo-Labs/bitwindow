import { Suspense } from 'react';
import { L1Overview } from '@/components/l1-overview';

export default function WalletPage() {
  return (
    <Suspense>
      <L1Overview />
    </Suspense>
  );
}
