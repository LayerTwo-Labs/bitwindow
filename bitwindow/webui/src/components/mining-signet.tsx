'use client';

import { MiningStrip } from '@/components/mining-parts';
import { errorText } from '@/components/l1-overview';
import { signetMiningText, useCoreNetworkInfo } from '@/lib/core-network';

/** Signet mining: one server signs every block. */
export function SignetMiningTab() {
  const info = useCoreNetworkInfo();
  return (
    <MiningStrip
      title="Signet"
      subtitle={info.data ? signetMiningText(info.data.addnodes, info.data.signetChallenge) : null}
      error={info.error ? errorText(info.error) : null}
    />
  );
}
