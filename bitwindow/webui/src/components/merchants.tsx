'use client';

import { type Column, DataTable } from '@/components/data-table';
import { Card } from '@/components/ui';
import { type ChainMerchant, chainMerchants } from '@/lib/merchants';
import { usePhone } from '@/lib/phone';

function MerchantLink({ merchant }: { merchant: ChainMerchant }) {
  return (
    <a href={merchant.url} target="_blank" rel="noopener noreferrer" className="text-accent underline">
      {merchant.name}
    </a>
  );
}

/** Merchants and services that accept Bitcoin. */
export function ChainMerchants() {
  const phone = usePhone();
  const columns: Column<ChainMerchant>[] = [
    { key: 'name', label: 'Name', width: '180px', cell: (m) => <MerchantLink merchant={m} /> },
    { key: 'description', label: 'Description', width: 'minmax(160px,1fr)', cell: (m) => <span title={m.description}>{m.description}</span> },
  ];
  return (
    <Card className="flex shrink-0 flex-col">
      <div className="flex flex-col gap-0.5 px-4 pt-[14px] pb-3">
        <h1 className="text-[16px] font-semibold max-sm:sr-only">Chain Merchants</h1>
        <p className="text-[13px] text-ink-2">Merchants and services that accept Bitcoin payments</p>
      </div>
      {phone ? (
        <ul aria-label="Chain Merchants" className="flex flex-col px-4 pb-2">
          {chainMerchants.map((m) => (
            <li key={m.name} className="flex flex-col gap-0.5 border-b border-sunken py-2 text-[13px] last:border-b-0">
              <span className="flex min-h-9 items-center">
                <MerchantLink merchant={m} />
              </span>
              <span className="text-[12px] text-ink-2">{m.description}</span>
            </li>
          ))}
        </ul>
      ) : (
        <DataTable label="Chain Merchants" columns={columns} rows={chainMerchants} rowId={(m) => m.name} empty="No merchants available" fit className="mx-2 pb-2" />
      )}
    </Card>
  );
}
