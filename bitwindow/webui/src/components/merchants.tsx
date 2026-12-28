'use client';

import { MorePage } from '@/components/more';
import { Panel, useBack } from '@/components/modern/page';
import { Row } from '@/components/modern/parts';
import { chainMerchants } from '@/lib/merchants';

/** The panel of merchants and services that accept Bitcoin. Each one opens in a new tab. */
export function ChainMerchantsPanel({ onClose }: { onClose: () => void }) {
  return (
    <Panel title="Chain Merchants" onClose={onClose}>
      <ul aria-label="Chain Merchants">
        {chainMerchants.map((m) => (
          <li key={m.name}>
            <a href={m.url} target="_blank" rel="noopener noreferrer" aria-label={m.name} className="block rounded-[12px] hover:bg-ink/[0.03]">
              <Row icon="externalLink" title={m.name} subtitle={m.description} subtitleLines={2} onClick={null} dim={false} />
            </a>
          </li>
        ))}
      </ul>
    </Panel>
  );
}

/** More, with Chain Merchants beside it. */
export function ChainMerchantsPage() {
  const back = useBack();
  return <MorePage panel={<ChainMerchantsPanel onClose={back} />} />;
}
