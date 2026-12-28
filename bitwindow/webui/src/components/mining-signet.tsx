'use client';

import { errorText } from '@/components/l1-overview';
import { ToolPage } from '@/components/modern/page';
import { Card, CardError } from '@/components/modern/parts';
import { signetMiningText, useCoreNetworkInfo } from '@/lib/core-network';

/** The Mining page on signet, where one server signs every block. */
export function SignetMiningTab() {
  const info = useCoreNetworkInfo();
  return (
    <ToolPage title="Mining">
      <Card title="Signet">
        {info.data && (
          <p className="line-clamp-6 text-[16px] leading-[1.25]">
            {signetMiningText(info.data.addnodes, info.data.signetChallenge)}
          </p>
        )}
        <CardError error={info.error ? errorText(info.error) : null} />
      </Card>
    </ToolPage>
  );
}
