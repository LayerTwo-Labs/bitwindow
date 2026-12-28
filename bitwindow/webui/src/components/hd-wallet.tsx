'use client';

import { useEffect, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { useCopy } from '@/components/modern/copy';
import { Field, FieldButton, Fields } from '@/components/modern/field';
import { ListCard, Panel, ToolPage } from '@/components/modern/page';
import { Amount, Button, CardError, Empty, GroupTitle, Link, RoundButton, Row, ValueRow } from '@/components/modern/parts';
import { useWide } from '@/components/modern/wide';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { middleEllipsis } from '@/lib/explorer';
import { shortId } from '@/lib/format';
import {
  defaultDerivationPath,
  entriesPerPage,
  type HdEntry,
  keyRows,
  type MasterKeys,
  masterKeys,
  noKeys,
  toEntries,
  withoutUse,
} from '@/lib/hd-wallet';
import { usePhone } from '@/lib/phone';
import { useBalance, useNetwork, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { useMoney } from '@/lib/unit';

const dots = '••••••';

type Shown = { mnemonic: string; path: string };

/** The HD Wallet Explorer. It forgets every key when it closes. */
export function HdWalletPage() {
  const money = useMoney();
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
  const [selected, setSelected] = useState<string | null>(null);
  const { copy, error: copyError } = useCopy();
  const [wideRef, wide] = useWide<HTMLDivElement>();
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
      if (id !== run.current) {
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
      const res = await manager.exploreSeed({ walletId: active, basePath: '', startIndex: 0, count: 0 });
      if (id !== run.current || edit !== edits.current || live.current.activeId !== active) {
        return;
      }
      setHideSecrets(true);
      setHidePrivateKeys(true);
      setWalletId(active);
      setWalletMnemonic(res.mnemonic);
      changeInputs(res.mnemonic, res.basePath);
    } catch (err) {
      if (id === run.current) {
        setError(`Error loading wallet mnemonic: ${errorText(err)}`);
      }
    }
  };

  const generateRandomMnemonic = async () => {
    setError(null);
    const edit = edits.current;
    try {
      const res = await manager.generateMnemonic({});
      if (edit !== edits.current) {
        return;
      }
      setHideSecrets(true);
      setHidePrivateKeys(true);
      changeInputs(res.mnemonic, typedPath);
    } catch (err) {
      setError(`Error generating random mnemonic: ${errorText(err)}`);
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
  const togglePrivateKeys = () => setHidePrivateKeys(!hidePrivateKeys);
  const privateKeysLabel = hidePrivateKeys ? 'Show Private Keys' : 'Hide Private Keys';
  const balanceText = (e: HdEntry) => (e.balanceSats === null ? '—' : money.coin(e.balanceSats));

  const pages = (
    <div className="flex shrink-0 items-center gap-2.5">
      <Link label="Prev" onClick={canGoPrevious ? () => changePage(false) : null} />
      <span className="text-[14px] whitespace-nowrap text-ink-2">
        {`Page ${page + 1} · ${entries.length} address${entries.length === 1 ? '' : 'es'}`}
      </span>
      <Link label="Next" onClick={canGoNext ? () => changePage(true) : null} />
    </div>
  );

  const seed = (
    <Panel
      title="Seed"
      onClose={null}
      menu={
        hasMnemonic
          ? [
              { label: 'Copy', onSelect: () => copy(mnemonic) },
              { label: 'Clear', onSelect: clearAll },
            ]
          : undefined
      }
      footer={<Button label="Derive Addresses" onClick={canDerive ? deriveAddresses : null} />}
    >
      <Fields>
        <Field
          label="Mnemonic Seed"
          value={mnemonic}
          onChange={(text) => changeInputs(text, typedPath)}
          placeholder="Enter mnemonic seed phrase"
          type={hideSecrets ? 'password' : 'text'}
          trailing={
            <FieldButton icon={hideSecrets ? 'eye' : 'eyeOff'} label={hideSecrets ? 'Show' : 'Hide'} onClick={() => setHideSecrets(!hideSecrets)} />
          }
        />
        <Field
          label="Derivation Path"
          value={path}
          onChange={(text) => changeInputs(mnemonic, text)}
          placeholder={defaultPath}
        />
      </Fields>
      <CardError error={error ?? copyError} />
      <div className="h-2" />
      {rows.map((row) => (
        <ValueRow
          key={row.label}
          label={row.label}
          value={row.value === '' ? '—' : row.secret ? (hideSecrets ? dots : row.value) : middleEllipsis(row.value, 7)}
          title={row.secret ? undefined : row.value}
          onClick={row.value === '' ? undefined : () => copy(row.value)}
        />
      ))}
      <GroupTitle>Other Actions</GroupTitle>
      <Row icon="wallet" title="Use Wallet" onClick={() => void loadWalletMnemonic()} />
      <Row icon="refreshCw" title="Random" onClick={() => void generateRandomMnemonic()} />
    </Panel>
  );

  const open = selected === null ? null : (entries.find((e) => e.path === selected) ?? null);
  const panel =
    selected === null ? undefined : open === null ? (
      <Panel title={selected} onClose={() => setSelected(null)}>
        <Empty>Not on this page</Empty>
      </Panel>
    ) : (
      <Panel title={open.path} onClose={() => setSelected(null)} menu={[{ label: 'Copy Path', onSelect: () => copy(open.path) }]}>
        <ValueRow label="Address" value={open.address} onClick={() => copy(open.address)} />
        {tracksKeys && (
          <>
            <ValueRow label="Used" value={open.used === null ? '—' : open.used ? 'Yes' : 'No'} />
            <ValueRow label="Balance" value={balanceText(open)} />
          </>
        )}
        <ValueRow label="Public Key" value={open.publicKey} onClick={() => copy(open.publicKey)} />
        <ValueRow
          label="Private Key (WIF)"
          value={hidePrivateKeys ? dots : open.privateKey}
          onClick={hidePrivateKeys ? undefined : () => copy(open.privateKey)}
        />
        <CardError error={copyError} />
        <GroupTitle>Other Actions</GroupTitle>
        <Row icon={hidePrivateKeys ? 'eye' : 'eyeOff'} title={privateKeysLabel} onClick={togglePrivateKeys} />
      </Panel>
    );

  return (
    <div ref={wideRef} className="flex min-h-0 flex-1 flex-col">
      <ToolPage
        title="HD Wallet Explorer"
        actions={<RoundButton icon={hidePrivateKeys ? 'eye' : 'eyeOff'} label={privateKeysLabel} onClick={togglePrivateKeys} />}
        side={wide ? seed : undefined}
        panel={panel}
        phonePage
      >
        {!wide && seed}
        <ListCard
          title="Derived Addresses"
          trailing={phone ? undefined : pages}
          top={phone ? pages : undefined}
          empty="Enter a mnemonic and derivation path to derive addresses"
        >
          {entries.map((e) => (
            <Row
              key={e.path}
              icon="wallet"
              title={e.path}
              subtitle={[shortId(e.address, 6), ...(hidePrivateKeys ? [] : [e.privateKey])].join(' · ')}
              trailing={
                tracksKeys ? <Amount value={balanceText(e)} detail={e.used === null ? '' : e.used ? 'Used' : 'Not used'} /> : undefined
              }
              chevron
              onClick={() => setSelected(e.path === selected ? null : e.path)}
            />
          ))}
        </ListCard>
      </ToolPage>
    </div>
  );
}
