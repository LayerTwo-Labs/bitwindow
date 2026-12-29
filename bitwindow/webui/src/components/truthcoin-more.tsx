'use client';

import { useRouter } from 'next/navigation';
import { ToolPage } from '@/components/modern/page';
import { Card, Row, RowGrid } from '@/components/modern/parts';
import { chainWithdrawalsPath } from '@/lib/nav';
import { useBinaries } from '@/lib/queries';
import { type TruthcoinTab, truthcoinPages, truthcoinPath } from '@/lib/truthcoin';

/** Opens a Truthcoin page. */
export function useTruthcoinOpen(): (tab: TruthcoinTab) => void {
  const router = useRouter();
  return (tab) => router.push(truthcoinPath(tab));
}

/** The More page of Truthcoin: its pages, which open while the node runs. */
export function TruthcoinMore() {
  const open = useTruthcoinOpen();
  const router = useRouter();
  const running = useBinaries().data?.find((b) => b.name === 'truthcoin')?.running ?? false;
  return (
    <ToolPage title="More" back={false}>
      <section aria-label="Truthcoin">
        <Card title="Truthcoin">
          <RowGrid>
            {truthcoinPages.map((p) => (
              <Row
                key={p.tab}
                icon="layers"
                title={p.label}
                onClick={running ? () => open(p.tab) : null}
              />
            ))}
          </RowGrid>
        </Card>
      </section>
      <section aria-label="Parent Chain">
        <Card title="Parent Chain">
          <RowGrid>
            <Row icon="layers" title="Withdrawal Explorer" onClick={() => router.push(chainWithdrawalsPath('truthcoin'))} />
          </RowGrid>
        </Card>
      </section>
    </ToolPage>
  );
}
