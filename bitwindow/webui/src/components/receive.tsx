'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useId, useMemo, useState } from 'react';
import { encode } from 'uqr';
import { AddressType, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { missingPaymentCode, ReceiveLabelDialog } from '@/components/address-book';
import { CaretDownIcon, CopyIcon, SearchIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { SendReceiveTabs } from '@/components/send';
import { Button, Card, FieldLabel, InlineError, Menu, RowMenu, TextInput, copyText, cx } from '@/components/ui';
import { receiveLabels, useAddressBook } from '@/lib/address-book';
import { paymentRequest, type RequestFields } from '@/lib/bip21';
import { useExplorer } from '@/lib/core-network';
import { formatClock, formatCoin, formatDay, shortAddress, shortId } from '@/lib/format';
import { keys, useNetwork, useUtxos, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';

const typeNames: Partial<Record<AddressType, { menu: string; short: string }>> = {
  [AddressType.SEGWIT]: { menu: 'Segwit (bech32)', short: 'Segwit' },
  [AddressType.TAPROOT]: { menu: 'Taproot (bech32m)', short: 'Taproot' },
  [AddressType.LEGACY]: { menu: 'Legacy (P2PKH)', short: 'Legacy' },
};

/** The address type of a BIP32 path, from its purpose. */
export function pathType(path: string): string {
  const purpose = /^m\/(\d+)'/.exec(path)?.[1];
  return purpose === '86' ? 'Taproot' : purpose === '44' ? 'Legacy' : purpose === '84' ? 'Segwit' : '-';
}

export function QrCode({ text, size }: { text: string; size: number }) {
  const path = useMemo(() => {
    const qr = encode(text, { border: 0 });
    let d = '';
    qr.data.forEach((row, y) => {
      row.forEach((on, x) => {
        if (on) {
          d += `M${x} ${y}h1v1h-1z`;
        }
      });
    });
    return { d, size: qr.size };
  }, [text]);
  return (
    <svg width={size} height={size} viewBox={`0 0 ${path.size} ${path.size}`} shapeRendering="crispEdges" aria-label="QR code" role="img">
      <path d={path.d} fill="currentColor" />
    </svg>
  );
}

type TypeFilter = 'all' | 'receive' | 'change';

export function ReceivePage() {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const network = useNetwork();
  const wallets = useWallets();
  const active = wallets.data?.wallets.find((w) => w.id === wallets.data?.activeWalletId);
  const types = active?.receiveAddressTypes.length ? active.receiveAddressTypes : [AddressType.SEGWIT];
  const [chosenType, setType] = useState<AddressType | null>(null);
  const type = chosenType !== null && types.includes(chosenType) ? chosenType : types[0];
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [copied, setCopied] = useState(false);
  const book = useAddressBook();
  const labels = useMemo(() => receiveLabels(book.data ?? []), [book.data]);

  const current = useQuery({
    queryKey: [...keys.addresses, 'current', active?.id ?? '', type],
    queryFn: () => wallet.getNewAddress({ addressType: type }),
    enabled: !!active,
  });

  const newAddress = async () => {
    setBusy(true);
    setError(null);
    try {
      const res = await wallet.getNewAddress({ addressType: type, fresh: true });
      queryClient.setQueryData([...keys.addresses, 'current', active?.id ?? '', type], res);
      await queryClient.invalidateQueries({ queryKey: [...keys.addresses, 'list'] });
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  const copy = async () => {
    if (!current.data) {
      return;
    }
    setError(null);
    try {
      await copyText(request.request);
      setCopied(true);
      setTimeout(() => setCopied(false), 1500);
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    }
  };

  const address = current.data?.address ?? '';
  const payCode = active?.bip47PaymentCode ?? '';
  const saved = labels.get(address) ?? '';
  const [form, setForm] = useState({ address: '', saved: '', amount: '', label: '', message: '' });
  if (form.address !== address) {
    setForm({ address, saved, amount: '', label: saved, message: '' });
  } else if (form.saved !== saved) {
    setForm({ ...form, saved, label: form.label === form.saved ? saved : form.label });
  }
  const request = paymentRequest(address, form, network.ticker.symbol);
  const [savingLabel, setSavingLabel] = useState<{ address: string; saved: string; label: string } | null>(null);

  return (
    <>
      <SendReceiveTabs />
      <Card className="flex shrink-0 flex-wrap items-center gap-5 px-4 py-[14px]">
        <div className="flex h-[100px] w-[100px] shrink-0 items-center justify-center text-ink">
          {address ? <QrCode text={request.request} size={96} /> : null}
        </div>
        <div className="flex min-w-0 flex-1 basis-[200px] flex-col gap-1">
          <div className="flex items-center gap-2">
            <span className="text-[12px] font-semibold text-ink-2">Your address</span>
            <Menu
              align="left"
              items={types.map((t) => ({ label: typeNames[t]?.menu ?? `${t}`, checked: t === type, onSelect: () => setType(t) }))}
              trigger={(toggle) => (
                <button
                  type="button"
                  onClick={toggle}
                  className="flex h-[26px] items-center gap-1.5 rounded-control bg-sunken px-[10px] text-[13px] font-semibold whitespace-nowrap"
                >
                  {typeNames[type]?.menu ?? 'Address'}
                  <CaretDownIcon size={10} className="text-ink-2" />
                </button>
              )}
            />
          </div>
          <div className="truncate text-[18px] font-semibold" title={address}>
            {current.isPending ? '…' : address || '-'}
          </div>
          {current.data && (
            <div className="text-[12px] text-ink-2">
              {current.data.derivationPath || `Index ${current.data.index}`}
              {' · never used'}
            </div>
          )}
          {payCode && (
            <div className="flex items-center gap-1.5 text-[12px]">
              <span className="font-semibold whitespace-nowrap text-ink-2">BIP47 payment code</span>
              <span>{shortId(payCode, 10)}</span>
              <button type="button" aria-label="Copy payment code" className="text-ink-2 hover:text-ink" onClick={() => void copyText(payCode)}>
                <CopyIcon size={12} />
              </button>
            </div>
          )}
          {current.error && <InlineError>{errorText(current.error)}</InlineError>}
          <InlineError>{error}</InlineError>
          {address && (
            <RequestFieldsBlock
              fields={form}
              onChange={(change) => setForm({ ...form, ...change })}
              symbol={network.ticker.symbol}
              labelChanged={form.label.trim() !== saved}
              onSaveLabel={() => setSavingLabel({ address, saved, label: form.label.trim() })}
              address={address}
              request={request.request}
              errors={[request.amountError, request.requestError]}
            />
          )}
        </div>
        <div className="flex shrink-0 gap-2">
          <Button className="w-[104px]" onClick={copy} disabled={!address}>
            {copied ? 'Copied' : 'Copy'}
          </Button>
          <Button variant="secondary" busy={busy} onClick={newAddress} disabled={!active}>
            New address
          </Button>
        </div>
      </Card>
      <AddressTable
        symbol={network.ticker.symbol}
        walletId={active?.id ?? ''}
        labels={labels}
        paymentCode={book.isSuccess ? missingPaymentCode(book.data, payCode) : ''}
      />
      {savingLabel && (
        <ReceiveLabelDialog
          address={savingLabel.address}
          label={savingLabel.saved}
          initial={savingLabel.label}
          paymentCode={book.isSuccess ? missingPaymentCode(book.data, payCode) : ''}
          onSaved={(label) => setForm((f) => (f.address === savingLabel.address ? { ...f, label } : f))}
          onClose={() => setSavingLabel(null)}
        />
      )}
    </>
  );
}

/** Amount, label and message of a payment request, and the request with a copy button. */
export function RequestFieldsBlock({
  fields,
  onChange,
  symbol,
  labelChanged,
  onSaveLabel,
  address,
  request,
  errors,
}: {
  fields: RequestFields;
  onChange: (change: Partial<RequestFields>) => void;
  symbol: string;
  labelChanged: boolean;
  onSaveLabel: () => void;
  address: string;
  request: string;
  errors: (string | null)[];
}) {
  const id = useId();
  const [copied, setCopied] = useState(false);
  const [copyError, setCopyError] = useState<string | null>(null);
  const copy = async () => {
    setCopyError(null);
    try {
      await copyText(request);
      setCopied(true);
      setTimeout(() => setCopied(false), 1500);
    } catch (err) {
      setCopyError(err instanceof Error ? err.message : String(err));
    }
  };
  return (
    <div className="mt-2 flex max-w-[640px] flex-col gap-2">
      <div className="grid gap-2 sm:grid-cols-3">
        <div className="min-w-0">
          <FieldLabel htmlFor={`${id}-amount`}>Amount</FieldLabel>
          <TextInput
            id={`${id}-amount`}
            inputMode="decimal"
            placeholder="Optional"
            value={fields.amount}
            onChange={(e) => onChange({ amount: e.target.value })}
            trailing={<span className="text-[12px] font-semibold text-ink-2">{symbol}</span>}
          />
        </div>
        <div className="min-w-0">
          <FieldLabel htmlFor={`${id}-label`}>Label</FieldLabel>
          <TextInput
            id={`${id}-label`}
            placeholder="Optional"
            value={fields.label}
            onChange={(e) => onChange({ label: e.target.value })}
            onKeyDown={(e) => {
              if (e.key === 'Enter' && labelChanged) {
                e.preventDefault();
                onSaveLabel();
              }
            }}
            trailing={
              labelChanged ? (
                <button
                  type="button"
                  className="-mr-2 flex h-8 items-center px-2 text-[12px] font-semibold hover:text-accent"
                  onClick={onSaveLabel}
                >
                  Save
                </button>
              ) : undefined
            }
          />
        </div>
        <div className="min-w-0">
          <FieldLabel htmlFor={`${id}-message`}>Message</FieldLabel>
          <TextInput
            id={`${id}-message`}
            placeholder="Optional"
            value={fields.message}
            onChange={(e) => onChange({ message: e.target.value })}
          />
        </div>
      </div>
      {[...errors, copyError].map((e) => e && <InlineError key={e}>{e}</InlineError>)}
      {request !== address && (
        <div>
          <FieldLabel>Payment request</FieldLabel>
          <div className="flex items-start gap-2 rounded-control bg-sunken px-4 py-[10px]">
            <span data-testid="payment-request" className="min-w-0 flex-1 text-[13px] break-all select-all">
              {request}
            </span>
            <button
              type="button"
              aria-label="Copy payment request"
              className="-m-1.5 flex min-h-[26px] min-w-[26px] items-center justify-center p-1.5 text-ink-2 hover:text-ink"
              onClick={() => void copy()}
            >
              {copied ? <span className="text-[12px] font-semibold">Copied</span> : <CopyIcon size={14} />}
            </button>
          </div>
        </div>
      )}
    </div>
  );
}

const columns = 'grid grid-cols-[minmax(160px,1fr)_146px_106px_130px_120px_30px] items-center';

function addressIndex(path: string): number {
  const last = Number(path.split('/').pop());
  return Number.isFinite(last) ? last : -1;
}

function AddressTable({
  symbol,
  walletId,
  labels,
  paymentCode,
}: {
  symbol: string;
  walletId: string;
  labels: Map<string, string>;
  paymentCode: string;
}) {
  const wallet = useClient(WalletManagerService);
  const list = useQuery({
    queryKey: [...keys.addresses, 'list', walletId],
    queryFn: async () => (await wallet.listReceiveAddresses({})).addresses,
    enabled: !!walletId,
  });
  const utxos = useUtxos();
  const [search, setSearch] = useState('');
  const [filter, setFilter] = useState<TypeFilter>('all');
  const [labeling, setLabeling] = useState<{ address: string; label: string } | null>(null);
  const explorer = useExplorer();

  const balances = useMemo(() => {
    const out = new Map<string, bigint>();
    for (const u of utxos.data ?? []) {
      out.set(u.address, (out.get(u.address) ?? 0n) + u.amountSats);
    }
    return out;
  }, [utxos.data]);

  const needle = search.trim().toLowerCase();
  const rows = (list.data ?? [])
    .map((a) => {
      const label = labels.get(a.address);
      return label ? { ...a, label } : a;
    })
    .filter(
      (a) =>
        (filter === 'all' || (filter === 'change') === a.isChange) &&
        (!needle || `${a.address} ${a.label}`.toLowerCase().includes(needle)),
    )
    .sort(
      (a, b) =>
        Number(a.isChange) - Number(b.isChange) || addressIndex(b.derivationPath) - addressIndex(a.derivationPath),
    );
  const filters: { value: TypeFilter; label: string }[] = [
    { value: 'all', label: 'All types' },
    { value: 'receive', label: 'Receive' },
    { value: 'change', label: 'Change' },
  ];

  return (
    <Card className="flex min-h-0 flex-1 flex-col">
      <div className="flex flex-wrap items-center gap-2 px-4 pt-[14px] pb-[10px]">
        <h2 className="flex-1 text-[16px] font-semibold">Addresses</h2>
        <label className="order-last flex h-8 w-full items-center sm:order-none sm:w-[220px] gap-2 rounded-control bg-sunken px-[10px] text-ink-2">
          <SearchIcon size={14} />
          <input
            aria-label="Search addresses"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="Search address or label"
            spellCheck={false}
            className="min-w-0 flex-1 bg-transparent text-[16px] text-ink outline-none sm:text-[13px]"
          />
        </label>
        <Menu
          items={filters.map((f) => ({ label: f.label, checked: f.value === filter, onSelect: () => setFilter(f.value) }))}
          trigger={(toggle) => (
            <button
              type="button"
              onClick={toggle}
              className="flex h-8 items-center gap-1.5 rounded-control bg-sunken px-[10px] text-[13px] font-semibold"
            >
              {filters.find((f) => f.value === filter)?.label}
              <CaretDownIcon size={12} className="text-ink-2" />
            </button>
          )}
        />
      </div>
      <div role="table" className="flex min-h-0 flex-1 flex-col overflow-auto pb-2">
        <div
          role="row"
          className={cx(
            columns,
            'sticky top-0 z-10 mx-2 h-[30px] shrink-0 border-b border-sunken bg-surface px-[10px] text-[12px] text-ink-2',
          )}
        >
          <span>Address</span>
          <span>Path</span>
          <span>Type</span>
          <span>Last used</span>
          <span className="text-right">Balance</span>
          <span />
        </div>
        {list.error ? (
          <div className="px-[18px] py-4">
            <InlineError>{errorText(list.error)}</InlineError>
          </div>
        ) : list.isPending ? (
          <div className="px-[18px] py-4 text-ink-2">Loading addresses</div>
        ) : rows.length === 0 ? (
          <div className="px-[18px] py-4 text-ink-2">{list.data?.length ? 'No address matches' : 'No addresses yet'}</div>
        ) : (
          rows.map((a) => {
            const used = a.lastUsedAt ? new Date(Number(a.lastUsedAt.seconds) * 1000) : null;
            return (
              <div key={a.address} role="row" className={cx(columns, 'mx-2 h-[55px] shrink-0 border-b border-sunken px-[10px]')}>
                <div className="flex min-w-0 flex-col pr-3">
                  <span className="truncate text-[13px] font-semibold" title={a.address}>
                    {shortAddress(a.address, 26, 7)}
                  </span>
                  <span className="truncate text-[12px] text-ink-2">{a.label || 'No label'}</span>
                </div>
                <span className="truncate text-[13px]">{a.derivationPath || '-'}</span>
                <div className="flex flex-col">
                  <span className="text-[13px]">{pathType(a.derivationPath)}</span>
                  <span className="text-[12px] text-ink-2">{a.isChange ? 'Change' : 'Receive'}</span>
                </div>
                {used ? (
                  <div className="flex flex-col">
                    <span className="text-[13px]">{formatDay(used)}</span>
                    <span className="text-[12px] text-ink-2">{formatClock(used)}</span>
                  </div>
                ) : (
                  <span className="text-[13px]">Never</span>
                )}
                <div className="flex flex-col items-end">
                  <span className="text-[13px] font-semibold">{utxos.error ? '-' : formatCoin(balances.get(a.address) ?? 0n)}</span>
                  <span className="text-[12px] text-ink-2">{symbol}</span>
                </div>
                <RowMenu
                  label="Address menu"
                  items={[
                    {
                      label: a.label ? 'Update Label' : 'Add Label',
                      onSelect: () => setLabeling({ address: a.address, label: a.label }),
                    },
                    { label: 'Copy address', onSelect: () => void copyText(a.address) },
                    ...(explorer
                      ? [
                          {
                            label: 'View on mempool.space',
                            onSelect: () => window.open(explorer.address(a.address), '_blank', 'noopener,noreferrer'),
                          },
                        ]
                      : []),
                  ]}
                />
              </div>
            );
          })
        )}
      </div>
      {labeling && (
        <ReceiveLabelDialog
          address={labeling.address}
          label={labeling.label}
          paymentCode={paymentCode}
          onClose={() => setLabeling(null)}
        />
      )}
    </Card>
  );
}
