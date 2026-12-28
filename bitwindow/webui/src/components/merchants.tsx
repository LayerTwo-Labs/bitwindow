'use client';

import { Panel } from '@/components/modern/page';
import { Row } from '@/components/modern/parts';
import { chainMerchants } from '@/lib/merchants';

/** Merchants and services that accept Bitcoin. Each one opens in a new tab. */
export function ChainMerchants() {
  return (
    <div className="mx-auto w-full max-w-[480px]">
      <Panel title="Chain Merchants" onClose={null}>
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
    </div>
  );
}
