'use client';

import { type ReactNode, useEffect, useRef, useState } from 'react';
import { DataTable, type Column } from '@/components/data-table';
import { CopyIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { Button, Card, DotsMenu, FieldLabel, IconButton, InlineError, TextInput, copyText, cx } from '@/components/ui';
import { WalletPasswordField, withWalletPassword } from '@/components/wallet-password';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { formatCoin } from '@/lib/format';
import {
  chainPath,
  defaultDerivationPath,
  displayKey,
  entriesPerPage,
  type HdEntry,
  isPasswordRefusal,
  keyPreviewLength,
  keyRows,
  type MasterKeys,
  masterKeys,
  middleCut,
  noKeys,
  toEntries,
  withoutUse,
} from '@/lib/hd-wallet';
import { useBalance, useNetwork, useWalletStatus, useWallets } from '@/lib/queries';
import { usePhone } from '@/lib/phone';
import { useClient } from '@/lib/rpc';

/** The HD Wallet Explorer. It asks for the wallet password first, and forgets every key when it closes. */
export function HdWalletPage() {
  const wallet = useClient(WalletManagerService);
  const status = useWalletStatus();
  const [password, setPassword] = useState<string | null>(null);
  const [refused, setRefused] = useState<string | null>(null);
  const encrypted = status.data?.encrypted;

  if (status.error) {
    return <InlineError>{errorText(status.error)}</InlineError>;
  }
  if (encrypted === undefined) {
    return null;
  }
  const key = encrypted ? password : '';
  if (key === null) {
    return (
      <PasswordStep
        error={refused}
        onOpen={async (p) => {
          setRefused(null);
          try {
            await wallet.checkWalletPassword({ password: p }, withWalletPassword(p));
            setPassword(p);
          } catch (err) {
            setRefused(errorText(err));
          }
        }}
      />
    );
  }
  return (
    <HdExplorer
      password={key}
      onRefused={(message) => {
        setPassword(null);
        setRefused(message);
      }}
    />
  );
}

function PasswordStep({ error, onOpen }: { error: string | null; onOpen: (password: string) => Promise<void> }) {
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  return (
    <Card className="flex flex-col gap-3 p-4 sm:w-[340px]">
      <h2 className="text-[16px] font-semibold">HD Wallet Explorer</h2>
      <form
        className="flex flex-col gap-3"
        onSubmit={(e) => {
          e.preventDefault();
          setBusy(true);
          void onOpen(password).finally(() => {
            setPassword('');
            setBusy(false);
          });
        }}
      >
        <WalletPasswordField id="hd-password" value={password} onChange={setPassword} autoFocus readOnly={busy} />
        <InlineError>{error}</InlineError>
        <Button type="submit" busy={busy} disabled={password === ''}>
          Continue
        </Button>
      </form>
    </Card>
  );
}

type Shown = { mnemonic: string; path: string };

function HdExplorer({ password, onRefused }: { password: string; onRefused: (message: string) => void }) {
  const manager = useClient(WalletManagerService);
  const network = useNetwork();
  const wallets = useWallets();
  const balance = useBalance();
  const phone = usePhone();
  const activeId = wallets.data?.activeWalletId ?? null;

  const [mnemonic, setMnemonicText] = useState('');
  const [typedPath, setTypedPath] = useState<string | null>(null);
  const [entries, setEntries] = useState<HdEntry[]>([]);
  const [keys, setKeys] = useState<MasterKeys>(noKeys);
  const [tracksKeys, setTracksKeys] = useState(false);
  const [page, setPage] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [hideSecrets, setHideSecrets] = useState(true);
  const [hidePrivateKeys, setHidePrivateKeys] = useState(true);
  const [walletId, setWalletId] = useState<string | null>(null);
  const [walletMnemonic, setWalletMnemonic] = useState('');

  const defaultPath = defaultDerivationPath(network.id);
  const path = typedPath ?? defaultPath;
  const run = useRef(0);
  const askedPage = useRef(0);
  const edits = useRef(0);
  const shown = useRef<Shown | null>(null);
  const live = useRef({ mnemonic, path, activeId, tracksKeys });
  live.current = { mnemonic, path, activeId, tracksKeys };

  const exploresWallet = walletId !== null && mnemonic.trim() === walletMnemonic;
  const hasMnemonic = mnemonic.trim() !== '';
  const canDerive = hasMnemonic && path.trim() !== '';
  const options = withWalletPassword(password);

  const inputsAre = (m: string, p: string) => live.current.mnemonic.trim() === m && live.current.path.trim() === p;

  const dropKeys = () => {
    run.current += 1;
    shown.current = null;
    setKeys(noKeys);
    setTracksKeys(false);
    setEntries([]);
    setPage(0);
    askedPage.current = 0;
  };

  const changeInputs = (m: string, p: string | null) => {
    edits.current += 1;
    setMnemonicText(m);
    setTypedPath(p);
    live.current = { ...live.current, mnemonic: m, path: p ?? defaultPath };
    const was = shown.current;
    if (was && !(m.trim() === was.mnemonic && (p ?? defaultPath).trim() === was.path)) {
      dropKeys();
    }
  };

  const refuse = (err: unknown): boolean => {
    if (!isPasswordRefusal(err)) {
      return false;
    }
    onRefused(errorText(err));
    return true;
  };

  const clearAll = () => {
    setWalletId(null);
    setWalletMnemonic('');
    setHideSecrets(true);
    setHidePrivateKeys(true);
    dropKeys();
    changeInputs('', typedPath);
    setError(null);
  };

  const explore = async (target: number) => {
    const m = live.current.mnemonic.trim();
    const p = live.current.path.trim();
    const id = ++run.current;
    askedPage.current = target;
    setError(null);
    try {
      const fromWallet = exploresWallet && walletId !== null ? walletId : '';
      const res = await manager.exploreSeed(
        {
          mnemonic: fromWallet === '' ? m : '',
          walletId: fromWallet,
          basePath: p,
          startIndex: target * entriesPerPage,
          count: entriesPerPage,
        },
        options,
      );
      if (id !== run.current || !inputsAre(m, p)) {
        return;
      }
      shown.current = { mnemonic: m, path: p };
      setPage(target);
      setKeys(masterKeys(res));
      setTracksKeys(res.walletTracksKeys);
      setEntries(toEntries(res.keys));
      if (res.useError !== '') {
        setError(`Couldn't read Used and Balance: ${res.useError}`);
      }
    } catch (err) {
      if (refuse(err) || id !== run.current) {
        return;
      }
      setEntries((kept) => withoutUse(kept));
      setError(`Error deriving keys: ${errorText(err)}`);
    }
  };

  const loadWalletMnemonic = async () => {
    setError(null);
    const active = live.current.activeId;
    if (active === null) {
      setError("Couldn't load wallet mnemonic");
      return;
    }
    const id = ++run.current;
    const edit = edits.current;
    try {
      const res = await manager.exploreSeed({ walletId: active, basePath: '', startIndex: 0, count: 0 }, options);
      if (id !== run.current || edit !== edits.current || live.current.activeId !== active) {
        return;
      }
      setHideSecrets(true);
      setHidePrivateKeys(true);
      setWalletId(active);
      setWalletMnemonic(res.mnemonic);
      changeInputs(res.mnemonic, res.basePath);
    } catch (err) {
      if (refuse(err)) {
        return;
      }
      if (id === run.current) {
        setError(`Error loading wallet mnemonic: ${errorText(err)}`);
      }
    }
  };

  const generateRandomMnemonic = async () => {
    setError(null);
    const edit = edits.current;
    try {
      const res = await manager.generateMnemonic({}, options);
      if (edit !== edits.current) {
        return;
      }
      setHideSecrets(true);
      setHidePrivateKeys(true);
      changeInputs(res.mnemonic, typedPath);
    } catch (err) {
      if (!refuse(err)) {
        setError(`Error generating random mnemonic: ${errorText(err)}`);
      }
    }
  };

  const deriveAddresses = () => {
    if (!hasMnemonic) {
      setError('Please enter a mnemonic seed phrase');
      return;
    }
    void explore(0);
  };

  const changePage = (next: boolean) => {
    if (!next && page === 0) {
      return;
    }
    void explore(next ? page + 1 : page - 1);
  };

  const copy = (text: string, done: string) => {
    copyText(text).then(
      () => setNotice(done),
      (err: unknown) => setNotice(errorText(err)),
    );
  };

  const lastActive = useRef(activeId);
  // biome-ignore lint/correctness/useExhaustiveDependencies: runs only on a wallet switch
  useEffect(() => {
    if (lastActive.current === activeId) {
      return;
    }
    lastActive.current = activeId;
    if (walletId === null || activeId === walletId) {
      return;
    }
    if (activeId !== null && hasMnemonic && !exploresWallet) {
      setWalletId(activeId);
      setWalletMnemonic('');
      return;
    }
    clearAll();
    setTypedPath(null);
  }, [activeId]);

  const balanceData = balance.data;
  const lastBalance = useRef(balanceData);
  // biome-ignore lint/correctness/useExhaustiveDependencies: runs only on a balance change
  useEffect(() => {
    if (lastBalance.current === balanceData) {
      return;
    }
    lastBalance.current = balanceData;
    if (live.current.tracksKeys) {
      void explore(askedPage.current);
    }
  }, [balanceData]);

  const rows = keyRows(keys);
  const canGoPrevious = page > 0 && entries.length > 0;
  const canGoNext = entries.length > 0;
  const noticeLine = notice && (
    <div role="status" className="text-[13px] text-ink-2">
      {notice}
    </div>
  );

  const mnemonicField = (
    <TextInput
      aria-label="Mnemonic Seed"
      type={hideSecrets ? 'password' : 'text'}
      placeholder="Enter mnemonic seed phrase"
      autoCapitalize="none"
      autoCorrect="off"
      value={mnemonic}
      onChange={(e) => changeInputs(e.target.value, typedPath)}
    />
  );
  const pathField = (
    <TextInput
      id="hd-path"
      aria-label="Derivation Path"
      placeholder={defaultPath}
      autoCapitalize="none"
      autoCorrect="off"
      value={path}
      onChange={(e) => changeInputs(mnemonic, e.target.value)}
    />
  );
  const deriveButton = (
    <Button disabled={!canDerive} onClick={deriveAddresses} className="shrink-0">
      Derive Addresses
    </Button>
  );
  const showHide = hideSecrets ? 'Show' : 'Hide';

  const small = phone ? 'h-8 px-3 text-[13px]' : undefined;
  const pager = (
    <>
      <Button variant={phone ? 'secondary' : 'ghost'} className={small} onClick={() => setHidePrivateKeys(!hidePrivateKeys)}>
        {hidePrivateKeys ? 'Show Private Keys' : 'Hide Private Keys'}
      </Button>
      <div className={cx('flex items-center gap-2', phone ? 'ml-auto' : 'ml-2')}>
        <Button variant={phone ? 'secondary' : 'ghost'} className={small} disabled={!canGoPrevious} onClick={() => changePage(false)}>
          Prev
        </Button>
        <span className="text-[13px] whitespace-nowrap">{`Page ${page + 1}`}</span>
        <Button variant={phone ? 'secondary' : 'ghost'} className={small} disabled={!canGoNext} onClick={() => changePage(true)}>
          Next
        </Button>
      </div>
    </>
  );

  const table = (
    <AddressTable
      entries={entries}
      hidePrivateKeys={hidePrivateKeys}
      showWalletUse={tracksKeys}
      phone={phone}
      onCopy={(text, label) => copy(text, `${label} copied to clipboard`)}
    />
  );

  const addresses = (
    <Card className={cx('flex min-w-0 flex-col', !phone && 'min-h-0 flex-1')}>
      <div className="flex flex-wrap items-center gap-2 px-4 pt-[14px] pb-[10px]">
        <div className="flex min-w-0 flex-1 flex-col">
          <h2 className="truncate text-[16px] font-semibold">Derived Addresses</h2>
          <p className="text-[12px] text-ink-2">{`${entries.length} address(es)`}</p>
        </div>
        {!phone && <div className="flex items-center gap-2">{pager}</div>}
      </div>
      {phone && <div className="flex flex-wrap items-center gap-2 px-4 pb-2">{pager}</div>}
      {table}
    </Card>
  );

  if (phone) {
    return (
      <div className="flex flex-col gap-4">
        <Card className="flex min-w-0 flex-col gap-3 p-4">
          <h2 className="text-[16px] font-semibold">HD Wallet Explorer</h2>
          <InlineError>{error}</InlineError>
          <div className="text-[13px]">Mnemonic Seed</div>
          <div className="flex flex-wrap gap-2">
            <Button variant="secondary" onClick={() => void loadWalletMnemonic()}>
              Use Wallet
            </Button>
            <Button variant="secondary" onClick={() => void generateRandomMnemonic()}>
              Random
            </Button>
          </div>
          {mnemonicField}
          <div className="flex flex-wrap gap-2">
            <Button variant="secondary" disabled={!hasMnemonic} onClick={() => copy(mnemonic, 'Mnemonic copied to clipboard')}>
              Copy
            </Button>
            <Button variant="secondary" disabled={!hasMnemonic} onClick={clearAll}>
              Clear
            </Button>
            <Button variant="secondary" onClick={() => setHideSecrets(!hideSecrets)}>
              {showHide}
            </Button>
          </div>
          <div className="flex items-end gap-3">
            <div className="min-w-0 flex-1">
              <FieldLabel htmlFor="hd-path">Derivation Path</FieldLabel>
              {pathField}
            </div>
            {deriveButton}
          </div>
          {noticeLine}
          <div className="flex flex-col divide-y divide-line">
            {rows.map((row) => (
              <KeyLine
                key={row.label}
                label={row.label}
                value={displayKey(row.value, row.secret, hideSecrets)}
                action={
                  <Button
                    variant="ghost"
                    className="h-7 px-2"
                    disabled={row.value === ''}
                    onClick={() => copy(row.value, `${row.label} copied to clipboard`)}
                  >
                    Copy
                  </Button>
                }
              />
            ))}
          </div>
        </Card>
        {addresses}
      </div>
    );
  }

  return (
    <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
      {addresses}
      <Card className="flex w-full shrink-0 flex-col overflow-hidden md:w-[480px]">
        <h2 className="px-4 pt-4 pb-3 text-[16px] font-semibold">HD Wallet Explorer</h2>
        <div className="flex min-h-0 flex-1 flex-col gap-3 overflow-y-auto px-4 pb-4">
          <InlineError>{error}</InlineError>
          <div className="flex items-center gap-2">
            <div className="flex-1 text-[13px] font-semibold">Mnemonic Seed</div>
            <Button variant="secondary" className="h-8" onClick={() => setHideSecrets(!hideSecrets)}>
              {showHide}
            </Button>
            <DotsMenu
              label="Mnemonic Seed menu"
              items={[
                { label: 'Use Wallet', onSelect: () => void loadWalletMnemonic() },
                { label: 'Random', onSelect: () => void generateRandomMnemonic() },
                ...(hasMnemonic
                  ? [
                      { label: 'Copy', onSelect: () => copy(mnemonic, 'Mnemonic copied to clipboard') },
                      { label: 'Clear', onSelect: clearAll },
                    ]
                  : []),
              ]}
            />
          </div>
          {mnemonicField}
          <label htmlFor="hd-path" className="text-[13px] font-semibold">
            Derivation Path
          </label>
          {pathField}
          {deriveButton}
          {noticeLine}
          <div className="flex flex-col gap-[13px] rounded-control bg-chip px-3 py-[13px]">
            {rows.map((row) => (
              <KeyLine
                key={row.label}
                label={`${row.label}:`}
                value={displayKey(row.value, row.secret, hideSecrets)}
                action={
                  row.value === '' ? null : (
                    <IconButton
                      label={`Copy ${row.label}`}
                      onClick={() => copy(row.value, `${row.label} copied to clipboard`)}
                    >
                      <CopyIcon size={14} />
                    </IconButton>
                  )
                }
              />
            ))}
          </div>
        </div>
      </Card>
    </div>
  );
}

function KeyLine({ label, value, action }: { label: string; value: string; action: ReactNode }) {
  return (
    <div className="flex items-start gap-2 py-1.5 text-[13px] leading-4">
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <div className="font-semibold">{label}</div>
        <div className="font-mono break-all text-ink-2">{value}</div>
      </div>
      {action}
    </div>
  );
}

/** The width of text in the 13 px monospace font. */
function monoWidth(chars: number): number {
  return Math.ceil(chars * 7.8) + 2;
}

function AddressTable({
  entries,
  hidePrivateKeys,
  showWalletUse,
  phone,
  onCopy,
}: {
  entries: HdEntry[];
  hidePrivateKeys: boolean;
  showWalletUse: boolean;
  phone: boolean;
  onCopy: (text: string, label: string) => void;
}) {
  const showPrivateKeys = !showWalletUse || !hidePrivateKeys;
  const mono = (text: string, title?: string) => (
    <span className="font-mono" title={title}>
      {text}
    </span>
  );
  const shownPath = (e: HdEntry) => (phone ? chainPath(e.path) : e.path);
  const balanceText = (e: HdEntry) => (e.balanceSats === null ? '—' : formatCoin(e.balanceSats));
  const longest = (text: (e: HdEntry) => string) => Math.max(4, ...entries.map((e) => text(e).length));
  const cutWidth = monoWidth(middleCut('x'.repeat(64)).length);
  const path: Column<HdEntry> = {
    key: 'path',
    label: 'Path',
    width: `${monoWidth(longest(shownPath))}px`,
    cell: (e) => mono(shownPath(e), e.path),
  };
  const address: Column<HdEntry> = {
    key: 'address',
    label: 'Address',
    width: phone ? 'minmax(0,1fr)' : `minmax(${cutWidth}px,1fr)`,
    cell: (e) => mono(middleCut(e.address), e.address),
  };
  const used: Column<HdEntry> = {
    key: 'used',
    label: 'Used',
    width: '50px',
    cell: (e) => (e.used === null ? '—' : e.used ? 'Yes' : 'No'),
  };
  const balance: Column<HdEntry> = {
    key: 'balance',
    label: 'Balance',
    width: `${monoWidth(longest(balanceText))}px`,
    cell: (e) => mono(balanceText(e)),
  };
  const publicKey: Column<HdEntry> = {
    key: 'publicKey',
    label: 'Public Key',
    width: `minmax(${cutWidth}px,1fr)`,
    cell: (e) => mono(middleCut(e.publicKey), e.publicKey),
  };
  const privateKey: Column<HdEntry> = {
    key: 'privateKey',
    label: 'Private Key (WIF)',
    width: `${monoWidth(keyPreviewLength + 1)}px`,
    cell: (e) => mono(hidePrivateKeys ? '•'.repeat(keyPreviewLength) : e.privateKey),
  };
  const columns = phone
    ? [path, address, ...(hidePrivateKeys ? (showWalletUse ? [balance] : []) : [privateKey])]
    : [path, address, ...(showWalletUse ? [used, balance] : []), publicKey, ...(showPrivateKeys ? [privateKey] : [])];
  return (
    <DataTable
      label="Derived Addresses"
      columns={columns}
      rows={entries}
      rowId={(e) => e.path}
      empty="Enter a mnemonic and derivation path to derive addresses"
      menu={(e) => [
        { label: 'Copy Path', onSelect: () => onCopy(e.path, 'Path') },
        { label: 'Copy Address', onSelect: () => onCopy(e.address, 'Address') },
        { label: 'Copy Public Key', onSelect: () => onCopy(e.publicKey, 'Public Key') },
        ...(hidePrivateKeys ? [] : [{ label: 'Copy Private Key (WIF)', onSelect: () => onCopy(e.privateKey, 'Private Key (WIF)') }]),
      ]}
      fit={phone}
      className={phone ? 'flex-none' : undefined}
    />
  );
}
