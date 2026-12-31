'use client';

import { useEffect } from 'react';
import { RegtestMiningTab } from '@/components/mining-regtest';
import { SignetMiningTab } from '@/components/mining-signet';
import { StratumMiningTab } from '@/components/mining-stratum';
import { useMiningKind } from '@/lib/mining-queries';
import { useRouter, useSearchParams } from '@/lib/navigation';

/** The Mining tab of the running network. A network with none goes back to the L1 overview. */
export function MiningPage() {
  const router = useRouter();
  const params = useSearchParams();
  const kind = useMiningKind();
  useEffect(() => {
    if (kind === null) {
      router.replace('/');
    }
  }, [kind, router]);
  if (kind === 'stratum') {
    return <StratumMiningTab requestedPool={params.get('pool')} />;
  }
  if (kind === 'signet') {
    return <SignetMiningTab />;
  }
  return kind === 'regtest' ? <RegtestMiningTab /> : null;
}
