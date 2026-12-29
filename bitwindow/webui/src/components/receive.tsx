'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useMemo, useState } from 'react';
import { Home } from '@/components/homepage';
import { errorText } from '@/components/l1-overview';
import { copyLabel, useCopy } from '@/components/modern/copy';
import { FieldRow, SavedRow } from '@/components/modern/field';
import { SearchListCard } from '@/components/modern/list-card';
import { Columns, type MenuItem, Panel, type Pill, useBack } from '@/components/modern/page';
import {
  Address,
  Button,
  CardError,
  ChoiceRow,
  Empty,
  FormError,
  Row,
  ValueRow,
} from '@/components/modern/parts';
import { Qr } from '@/components/modern/qr';
import { CoinAmount, unitInput } from '@/components/modern/unit';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { AddressType, type ReceiveAddress, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { addressBookKey, receiveLabels, useAddressBook } from '@/lib/address-book';
import { useAppRouter } from '@/lib/app-router';
import { paymentRequest } from '@/lib/bip21';
import { useExplorer } from '@/lib/core-network';
import { formatDateTime, formatDay, shortAddress } from '@/lib/format';
import { usePhone } from '@/lib/phone';
import { keys, useNetwork, useUtxos, useWallets } from '@/lib/queries';
import {
  type AddressKind,
  type AddressSort,
  addressKinds,
  addressSortLabels,
  addressTypeOf,
  addressTypeText,
  lastUsedSeconds,
  saveReceiveLabel,
  sortReceiveAddresses,
  useReceiveAddresses,
} from '@/lib/receive';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import { useMoney } from '@/lib/unit';
import { receiveAddressKey, useReceiveAddress } from '@/lib/wallet-hooks';

/** The address a payment goes to, its type, the payment request and the label. */
function useReceive() {
  const wallet = useClient(WalletManagerService);
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const queryClient = useQueryClient();
  const network = useNetwork();
  const money = useMoney();
  const wallets = useWallets();
  const active = wallets.data?.wallets.find((w) => w.id === wallets.data?.activeWalletId);
  const types = active?.receiveAddressTypes.length ? active.receiveAddressTypes : [AddressType.SEGWIT];
  const [chosenType, setChosen] = useState<AddressType | null>(null);
  const chosen = chosenType !== null && types.includes(chosenType) ? chosenType : null;
  const standard = useReceiveAddress('l1');
  const typedKey = [...keys.addresses, 'current', active?.id ?? '', chosen] as const;
  const typed = useQuery({
    queryKey: typedKey,
    queryFn: async () => (await wallet.getNewAddress({ addressType: chosen ?? AddressType.UNSPECIFIED })).address,
    enabled: chosen !== null,
  });
  const current = chosen === null ? standard : typed;
  const address = current.data ?? '';
  const type = chosen ?? addressTypeOf(address);
  const list = useReceiveAddresses(active?.id ?? '');
  const book = useAddressBook();
  const labels = useMemo(() => receiveLabels(book.data ?? []), [book.data]);
  const saved = labels.get(address) ?? '';
  const payCode = active?.bip47PaymentCode ?? '';
  const [form, setForm] = useState({ address: '', saved: '', amount: '', label: '', message: '' });
  if (form.address !== address) {
    setForm({ address, saved, amount: '', label: saved, message: '' });
  } else if (form.saved !== saved) {
    setForm({ ...form, saved, label: form.label === form.saved ? saved : form.label });
  }
  const request = paymentRequest(address, form, network.ticker.symbol);
  const [busy, setBusy] = useState(false);
  const [newError, setNewError] = useState<string | null>(null);
  const [labelError, setLabelError] = useState<string | null>(null);

  const newAddress = async () => {
    setBusy(true);
    setNewError(null);
    try {
      const res = await wallet.getNewAddress({ addressType: type, fresh: true });
      queryClient.setQueryData(chosen === null ? receiveAddressKey('l1') : typedKey, res.address);
      await queryClient.invalidateQueries({ queryKey: [...keys.addresses, 'list'] });
    } catch (err) {
      setNewError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  const saveLabel = async () => {
    const label = form.label.trim();
    if (!address || label === saved) {
      return;
    }
    setLabelError(null);
    try {
      await saveReceiveLabel(bitwindowd, address, label, book.data ?? [], book.isSuccess ? payCode : '');
      await queryClient.invalidateQueries({ queryKey: addressBookKey });
    } catch (err) {
      setLabelError(`Could not save the label: ${errorText(err)}`);
    }
  };

  const failed = current.error ?? wallets.error;
  return {
    address,
    type,
    types,
    choose: setChosen,
    entry: list.error ? undefined : list.data?.find((a) => a.address === address),
    addressError: failed ? errorText(failed) : newError,
    loading: current.isPending && !failed,
    refetch: () => void current.refetch(),
    payCode,
    form,
    setForm: (change: Partial<typeof form>) => setForm({ ...form, ...change }),
    request,
    amount: unitInput(money, form.amount, (amount) => setForm({ ...form, amount })),
    busy,
    newAddress: () => void newAddress(),
    labelError,
    saveLabel,
  };
}

type ReceiveView = 'home' | 'type' | 'request' | 'bip47';

/** The Receive panel of L1. */
export function ReceivePanel({ onClose }: { onClose: () => void }) {
  const router = useAppRouter();
  const model = useReceive();
  const { copy, error: copyError, copied } = useCopy();
  const [view, setView] = useState<ReceiveView>('home');
  const home = () => setView('home');
  const empty = model.address === '';
  const copyRequest = () => {
    copy(model.request.request);
    void model.saveLabel();
  };

  if (view === 'type') {
    const path = model.entry?.derivationPath ?? '';
    return (
      <Panel title="Address Type" onBack={home} onClose={onClose} footer={<Button label="Done" onClick={home} />}>
        {model.types.map((t) => {
          const text = addressTypeText(t, model.address);
          return (
            <ChoiceRow
              key={t}
              icon="arrowDown"
              title={text.name}
              subtitle={text.detail}
              selected={t === model.type}
              onClick={() => model.choose(t)}
            />
          );
        })}
        <div className="h-2" />
        {path && <ValueRow label="Path" value={path} onClick={() => copy(path)} />}
        {model.entry && lastUsedSeconds(model.entry) === 0n && <ValueRow label="Last Used" value="Never used" />}
        <CardError error={model.addressError ?? copyError} />
      </Panel>
    );
  }

  if (view === 'request') {
    const request = model.request.request;
    return (
      <Panel
        title="Payment Request"
        onBack={home}
        onClose={onClose}
        footer={
          <>
            <FormError error={copyError} />
            <Button
              label={copyLabel(copied === model.request.request, 'Copy')}
              icon={copied === model.request.request ? 'check' : undefined}
              onClick={request === model.address ? null : copyRequest}
            />
          </>
        }
      >
        <FieldRow
          icon="coins"
          label={`Amount, ${model.amount.symbol}`}
          placeholder="Optional"
          value={model.amount.value}
          onChange={model.amount.onChange}
          error={model.request.amountError}
          trailing={<span />}
        />
        <FieldRow
          icon="iconPen"
          label="Label"
          placeholder="Optional"
          value={model.form.label}
          onChange={(label) => model.setForm({ label })}
          onSubmit={() => void model.saveLabel()}
          error={model.labelError}
          trailing={<span />}
        />
        <FieldRow
          icon="messageCircle"
          label="Message"
          placeholder="Optional"
          value={model.form.message}
          onChange={(message) => model.setForm({ message })}
          error={model.request.requestError}
          trailing={<span />}
        />
        {request !== model.address && (
          <>
            <Qr data={request} address={model.address} />
            <p
              data-testid="payment-request"
              className="line-clamp-[12] text-center text-[14px] leading-[1.25] break-all text-ink-2 select-text"
            >
              {request}
            </p>
          </>
        )}
      </Panel>
    );
  }

  if (view === 'bip47') {
    return (
      <Panel
        title="BIP47 Payment Code"
        onBack={home}
        onClose={onClose}
        footer={
          <>
            <FormError error={copyError} />
            <Button
              label={copyLabel(copied === model.payCode, 'Copy')}
              icon={copied === model.payCode ? 'check' : undefined}
              onClick={model.payCode ? () => copy(model.payCode) : null}
            />
          </>
        }
      >
        {model.payCode ? (
          <Qr data={model.payCode} address={model.payCode} />
        ) : (
          <Empty>This wallet has no payment code</Empty>
        )}
      </Panel>
    );
  }

  return (
    <Panel
      title="Receive"
      onClose={onClose}
      footer={
        <div className="flex flex-col gap-2">
          {!empty && <FormError error={model.addressError} />}
          <FormError error={model.labelError ?? copyError} />
          {empty ? (
            <Button label="Generate New Address" onClick={model.loading ? null : model.refetch} />
          ) : (
            <>
              <Button
                label={copyLabel(copied === model.request.request, 'Copy')}
                icon={copied === model.request.request ? 'check' : undefined}
                onClick={copyRequest}
              />
              <Button label="New Address" secondary loading={model.busy} onClick={model.newAddress} />
            </>
          )}
        </div>
      }
    >
      <Qr
        data={empty ? null : model.request.request}
        address={model.address}
        error={model.addressError}
      />
      <Row
        icon="settings"
        title="Address Type"
        subtitle={addressTypeText(model.type, model.address).name}
        onClick={() => setView('type')}
      />
      <Row
        icon="iconPen"
        title="Payment Request"
        subtitle="Amount, label and message"
        onClick={empty ? null : () => setView('request')}
      />
      {model.payCode && <Row icon="iconDeposit" title="Your BIP47 Payment Code" onClick={() => setView('bip47')} />}
      <Row
        icon="menu"
        title="Addresses"
        onClick={() => router.push(addressesPath)}
      />
    </Panel>
  );
}

function usedText(address: ReceiveAddress, format: (date: Date) => string): string {
  const seconds = lastUsedSeconds(address);
  return seconds === 0n ? 'Never used' : format(new Date(Number(seconds) * 1000));
}

function labelText(address: ReceiveAddress): string {
  return address.label || (address.isChange ? 'Change' : 'No label');
}

/** The Addresses list of the wallet, with one address in the panel. */
export function AddressesList({ onOpen }: { onOpen: (address: string) => void }) {
  const wallets = useWallets();
  const list = useReceiveAddresses(wallets.data?.activeWalletId ?? '');
  const balances = useBalances();
  const book = useAddressBook();
  const labels = useMemo(() => receiveLabels(book.data ?? []), [book.data]);
  const keep = usePhone() ? 5 : 10;
  const [query, setQuery] = useState('');
  const [kind, setKind] = useState<AddressKind>('all');
  const [sort, setSort] = useState<{ column: AddressSort; ascending: boolean }>({
    column: 'last_used_at',
    ascending: false,
  });
  const all = (list.data ?? []).map((a) => {
    const label = labels.get(a.address);
    return label ? { ...a, label } : a;
  });
  const shown = sortReceiveAddresses(all, { query, kind, ...sort, balances: balances.data });
  const menu: MenuItem[] = [
    ...addressKinds.map((k) => ({ label: k.label, checked: k.value === kind, onSelect: () => setKind(k.value) })),
    ...addressSortLabels.map(({ column, label }) => ({
      label: column === sort.column ? `Sort by ${label} ${sort.ascending ? '↑' : '↓'}` : `Sort by ${label}`,
      checked: column === sort.column,
      onSelect: () => setSort({ column, ascending: column !== sort.column || !sort.ascending }),
    })),
  ];
  const pills: Pill[] =
    kind === 'all' ? [] : [{ label: addressKinds.find((k) => k.value === kind)?.label ?? kind, onClear: () => setKind('all') }];
  const failed = list.error ?? wallets.error ?? balances.error;
  return (
    <SearchListCard
      title="Addresses"
      query={query}
      onQuery={setQuery}
      searchHint="Search address or label"
      filter={menu}
      pills={pills}
      error={failed ? errorText(failed) : null}
      loading={list.isPending && !failed ? 'Waiting for enforcer to start and wallet to sync..' : null}
      empty={all.length === 0 ? 'No receive addresses yet' : 'No addresses match'}
    >
      {shown.map((a) => (
        <Row
          key={a.address}
          icon={a.isChange ? 'arrowRightLeft' : 'arrowDown'}
          title={labelText(a)}
          subtitle={`${shortAddress(a.address, keep, keep)} · ${usedText(a, formatDay)}`}
          trailing={<CoinAmount sats={balances.data.get(a.address) ?? 0n} />}
          chevron
          onClick={() => onOpen(a.address)}
        />
      ))}
    </SearchListCard>
  );
}

/** The coins at each address of the wallet. */
function useBalances() {
  const utxos = useUtxos();
  const data = useMemo(() => {
    const out = new Map<string, bigint>();
    for (const u of utxos.data ?? []) {
      out.set(u.address, (out.get(u.address) ?? 0n) + u.amountSats);
    }
    return out;
  }, [utxos.data]);
  return { data, error: utxos.error };
}

/** One address of the wallet, with its label. */
export function AddressPanel({ address, onClose }: { address: string; onClose: () => void }) {
  const money = useMoney();
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const queryClient = useQueryClient();
  const wallets = useWallets();
  const list = useReceiveAddresses(wallets.data?.activeWalletId ?? '');
  const balances = useBalances();
  const book = useAddressBook();
  const explorer = useExplorer();
  const { copy, error, copied } = useCopy();
  const entry = list.data?.find((a) => a.address === address);
  if (!entry) {
    return (
      <Panel title="Address" onClose={onClose}>
        {list.isPending ? null : <Empty>Not in this wallet</Empty>}
      </Panel>
    );
  }
  const label = receiveLabels(book.data ?? []).get(address) ?? entry.label;
  const type = addressTypeOf(address);
  const payCode = wallets.data?.wallets.find((w) => w.id === wallets.data?.activeWalletId)?.bip47PaymentCode ?? '';
  const saveLabel = async (text: string) => {
    await saveReceiveLabel(bitwindowd, address, text, book.data ?? [], book.isSuccess ? payCode : '');
    await queryClient.invalidateQueries({ queryKey: addressBookKey });
  };
  return (
    <Panel
      title={entry.isChange ? 'Change Address' : 'Receive Address'}
      onClose={onClose}
      footer={
        <div className="flex flex-col gap-2">
          <FormError error={error} />
          <Button label={copyLabel(copied === address, 'Copy')} icon={copied === address ? 'check' : undefined} onClick={() => copy(address)} />
          <Button
            label="View on mempool.space"
            secondary
            onClick={explorer ? () => window.open(explorer.address(address), '_blank', 'noopener,noreferrer') : null}
          />
        </div>
      }
    >
      <div className="pt-2 pb-3">
        <Address address={address} size={18} />
      </div>
      {book.isSuccess && <SavedRow label="Label" placeholder="No label" value={label} onSave={saveLabel} />}
      <ValueRow
        label="Balance"
        value={balances.error ? '-' : money.coin(balances.data.get(address) ?? 0n)}
      />
      <ValueRow label="Last Used" value={usedText(entry, formatDateTime)} />
      {type !== AddressType.UNSPECIFIED && <ValueRow label="Type" value={addressTypeText(type, address).name} />}
      {entry.derivationPath && (
        <ValueRow label="Path" value={entry.derivationPath} onClick={() => copy(entry.derivationPath)} />
      )}
    </Panel>
  );
}

const addressesPath = '/addresses';

/** The Home page with the Receive panel beside it. */
export function ReceivePage() {
  const back = useBack();
  return <Home panel={<ReceivePanel onClose={back} />} />;
}

/** The Addresses list of the wallet, with one address beside it. */
export function AddressesPage() {
  const [address, setAddress] = useState<string | null>(null);
  return (
    <Columns
      panel={address === null ? undefined : <AddressPanel key={address} address={address} onClose={() => setAddress(null)} />}
    >
      <AddressesList onOpen={setAddress} />
    </Columns>
  );
}
