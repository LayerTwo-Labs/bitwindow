'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { type ReactNode, useEffect, useRef, useState } from 'react';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { Dialog } from '@/components/dialog';
import { CheckIcon, CopyIcon, PlusIcon, QuestionIcon } from '@/components/icons';
import { descriptorArea, ImportDescriptorDialog } from '@/components/import-descriptor-dialog';
import { errorText } from '@/components/l1-overview';
import { FileButton } from '@/components/multisig-dialogs';
import { Select } from '@/components/news-parts';
import { cameraScanSupported, UrScanner } from '@/components/ur-scanner';
import { Button, Card, FieldLabel, IconButton, InlineError, RowMenu, StatusChip, TextInput, copyText, cx } from '@/components/ui';
import { type SeedEntryMode, WalletBackupPage } from '@/components/wallet-backup';
import { useWalletPassword } from '@/components/wallet-password';
import { downloadFile } from '@/lib/csv';
import { holdsPrivateKey, parseDescriptor } from '@/lib/descriptor';
import { useNodeMode, useWalletStatus, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { UrDecoder } from '@/lib/ur';
import { scanKeyFrame, type UrKey } from '@/lib/ur-key';
import {
  addKey,
  addressTypes,
  changeQuorum,
  changeScript,
  coreAvailable,
  coreImportCommand,
  type CreatedMultisig,
  createMultisig,
  createSingle,
  defaultProvider,
  descriptorPreview,
  effectiveProvider,
  emptyKeystore,
  hotScriptType,
  isFilled,
  isHeld,
  type Keystore,
  keysError,
  keystoreFromRaw,
  keystoreFromUrKey,
  keystoresFromPolicy,
  maxCosigners,
  multiScripts,
  parseKeyFile,
  type Provider,
  type Quorum,
  quorumLabel,
  removeKey,
  replaceKey,
  runsLocalBackends,
  singleScripts,
} from '@/lib/wallet-create';

export const createWalletPath = '/wallet/create';
export const restoreBackupPath = '/settings?section=wallet&page=restore';

type Open = { kind: 'paste' | 'scan' | 'rename' | 'seed'; index: number } | { kind: 'import'; text: string } | { kind: 'replace'; content: string };

const addressLabel = (s: string) => addressTypes[s] ?? s;

function badge(k: Keystore): { label: string; tone: 'success' | 'warning' } {
  return isHeld(k) ? { label: 'On disk (can sign)', tone: 'success' } : { label: 'Watch-only', tone: 'warning' };
}

/** Sets up a wallet over one key or many: seeds, watched xpubs, files and QR codes. More than one key makes it multisig. */
export function CreateWalletPage() {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const router = useRouter();
  const status = useWalletStatus();
  const wallets = useWallets();
  const nodeMode = useNodeMode();
  const walletPassword = useWalletPassword('create-wallet-password');

  const [q, setQ] = useState<Quorum>({ m: 1, n: 1, scriptType: 'wpkh', keystores: [emptyKeystore(0)], selected: 0 });
  const qRef = useRef(q);
  qRef.current = q;
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [providerPick, setProviderPick] = useState<Provider | null>(null);
  const [descText, setDescText] = useState<string | null>(null);
  const [descError, setDescError] = useState<string | null>(null);
  const [descPrivate, setDescPrivate] = useState(false);
  const [addressNote, setAddressNote] = useState<string | null>(null);
  const [pathError, setPathError] = useState<string | null>(null);
  const pathSeq = useRef(0);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [seedEntry, setSeedEntry] = useState<{ index: number; mode: SeedEntryMode } | null>(null);
  const [open, setOpen] = useState<Open | null>(null);
  const [created, setCreated] = useState<CreatedMultisig | null>(null);

  const single = q.n === 1;
  const selected = q.keystores[q.selected];
  const runsLocal = runsLocalBackends(nodeMode.data?.mode);
  const provider = effectiveProvider(providerPick ?? defaultProvider(nodeMode.data?.mode), single, q.scriptType, runsLocal);
  const pathScript = single ? hotScriptType(q.scriptType) : q.scriptType;
  const allFilled = q.keystores.every(isFilled);

  const paths = useQuery({
    queryKey: ['walletCreatePaths', pathScript, !single, q.selected],
    queryFn: () => wallet.listDerivationPaths({ scriptType: pathScript, multisig: !single, account: q.selected }),
    retry: false,
  });
  const needsPath = selected.derivationPath === '';
  useEffect(() => {
    const d = paths.data;
    if (!d || !needsPath) {
      return;
    }
    setQ((cur) => ({
      ...cur,
      keystores: cur.keystores.map((k, i) => (i === cur.selected && k.derivationPath === '' ? { ...k, derivationPath: d.defaultPath } : k)),
    }));
  }, [paths.data, needsPath]);

  const update = (next: (cur: Quorum) => Quorum) => {
    setQ(next);
    setDescText(null);
    setDescError(null);
    setDescPrivate(false);
  };

  const setKeystore = (index: number, k: Keystore) => update((cur) => ({ ...cur, keystores: cur.keystores.map((old, i) => (i === index ? k : old)) }));

  const select = (index: number) => {
    setQ((cur) => ({ ...cur, selected: index }));
    setPathError(null);
  };

  const derive = (k: Keystore, index: number, cur: Quorum, callOptions: { headers?: Record<string, string> }) =>
    wallet.deriveKeystore(
      {
        mnemonic: k.mnemonic ?? '',
        passphrase: k.passphrase ?? '',
        scriptType: cur.n === 1 ? hotScriptType(cur.scriptType) : cur.scriptType,
        multisig: cur.n !== 1,
        account: index,
        derivationPath: k.derivationPath,
      },
      callOptions,
    );

  const onPathChanged = async (index: number, raw: string) => {
    setQ((cur) => ({
      ...cur,
      keystores: cur.keystores.map((k, i) => (i === index ? { ...k, derivationPath: raw } : k)),
    }));
    const seq = ++pathSeq.current;
    let res: Awaited<ReturnType<typeof wallet.validateDerivationPath>>;
    try {
      res = await wallet.validateDerivationPath({ path: raw, multisig: qRef.current.n !== 1 });
    } catch (err) {
      if (seq === pathSeq.current) {
        setPathError(errorText(err));
      }
      return;
    }
    if (seq !== pathSeq.current) {
      return;
    }
    setPathError(null);
    const cur = qRef.current;
    const switchScript = cur.n === 1 && res.scriptType !== '' && res.scriptType !== cur.scriptType;
    if (switchScript) {
      setAddressNote(`Changed to ${addressLabel(res.scriptType)} to match this derivation path.`);
    }
    update((c) => ({
      ...c,
      scriptType: switchScript ? res.scriptType : c.scriptType,
      keystores: c.keystores.map((k, i) => {
        if (i !== index || !isFilled(k)) {
          return k;
        }
        return isHeld(k) ? { ...k, stale: true } : { ...k, originPath: res.normalized.slice(2) };
      }),
    }));
  };

  const onDescriptorChanged = (raw: string) => {
    setDescText(raw);
    setDescPrivate(false);
    if (raw.trim() === '') {
      setDescError(null);
      return;
    }
    if (holdsPrivateKey(raw)) {
      setDescPrivate(true);
      setDescError('This descriptor holds private keys');
      return;
    }
    const policy = parseDescriptor(raw);
    if (typeof policy === 'string') {
      setDescError(policy);
      return;
    }
    setError(null);
    setDescError(null);
    setAddressNote(null);
    setQ((cur) => ({
      m: policy.m,
      n: policy.n,
      scriptType: policy.scriptType,
      keystores: keystoresFromPolicy(policy.keys, cur.keystores),
      selected: Math.min(cur.selected, policy.n - 1),
    }));
  };

  const applyConfig = async (content: string) => {
    setError(null);
    setBusy(true);
    try {
      const resp = await wallet.parseMultisigConfig({ content });
      update((cur) => ({
        m: resp.m,
        n: resp.n,
        scriptType: resp.scriptType || cur.scriptType,
        keystores: keystoresFromPolicy(resp.cosigners.map((c) => ({ ...c, xprv: '' }))),
        selected: Math.min(cur.selected, resp.n - 1),
      }));
    } catch (err) {
      setError(`Could not parse descriptor: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  const importConfig = (content: string) => {
    if (qRef.current.keystores.some(isHeld)) {
      setOpen({ kind: 'replace', content });
      return;
    }
    void applyConfig(content);
  };

  const next = async () => {
    if (busy) {
      return;
    }
    setError(null);
    const keyErr = keysError(q.keystores);
    if (keyErr) {
      setError(keyErr);
      return;
    }
    const callOptions = walletPassword.take();
    setBusy(true);
    const cur = q;
    const keystores = cur.keystores.slice();
    try {
      for (let i = 0; i < keystores.length; i++) {
        const k = keystores[i];
        if (!isHeld(k) || !k.stale) {
          continue;
        }
        const d = await derive(k, i, cur, callOptions);
        keystores[i] = {
          ...k,
          xpub: d.xpub,
          derivationPath: `m/${d.originPath}`,
          originPath: d.originPath,
          fingerprint: d.fingerprint,
          descriptor: d.descriptor || undefined,
          stale: false,
        };
      }
    } catch (err) {
      setBusy(false);
      setError(`Failed to derive key: ${errorText(err)}`);
      return;
    }
    setQ((c) => ({ ...c, keystores }));
    const opts = { taken: (wallets.data?.wallets ?? []).map((w) => w.name), provider, callOptions };
    try {
      const err = keysError(keystores);
      if (err) {
        throw new Error(err);
      }
      if (cur.n === 1) {
        const k = keystores[0];
        const scriptType = hotScriptType(cur.scriptType);
        await createSingle(
          wallet,
          isHeld(k)
            ? {
                scriptType,
                mnemonic: k.mnemonic,
                passphrase: k.passphrase,
                derivationPath: k.derivationPath || undefined,
              }
            : { scriptType, xpubOrDescriptor: k.descriptor || descriptorPreview({ ...cur, keystores }) },
          opts,
        );
        await queryClient.invalidateQueries();
        router.push('/');
        return;
      }
      setCreated(await createMultisig(wallet, { m: cur.m, n: cur.n, scriptType: cur.scriptType, keystores }, opts));
      await queryClient.invalidateQueries();
    } catch (err) {
      setError(`Failed to create wallet: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  if (seedEntry) {
    const { index, mode } = seedEntry;
    return (
      <WalletBackupPage
        mode={mode}
        onBack={() => setSeedEntry(null)}
        onSeed={async (seed, callOptions) => {
          const cur = qRef.current;
          const slot = cur.keystores[index];
          const d = await derive({ ...slot, mnemonic: seed.mnemonic, passphrase: seed.passphrase }, index, cur, callOptions);
          setKeystore(index, {
            owner: slot.owner,
            xpub: d.xpub,
            mnemonic: seed.mnemonic,
            passphrase: seed.passphrase || undefined,
            derivationPath: `m/${d.originPath}`,
            originPath: d.originPath,
            fingerprint: d.fingerprint,
            descriptor: d.descriptor || undefined,
            source: 'software',
          });
          setSeedEntry(null);
        }}
      />
    );
  }

  const keyMenu = (index: number, k: Keystore) => [
    ...(isFilled(k) ? [{ label: 'Rename key', onSelect: () => setOpen({ kind: 'rename', index }) }] : []),
    ...(q.n > 1
      ? [
          {
            label: 'Delete key',
            onSelect: () => {
              update((cur) => removeKey(cur, index));
              setPathError(null);
            },
          },
        ]
      : []),
  ];

  const options = paths.data?.options ?? [];
  const pathRow = (
    <div className="flex flex-col gap-1.5">
      <FieldLabel htmlFor="derivation-path">Derivation Path</FieldLabel>
      <div className="flex flex-col gap-2 sm:flex-row sm:items-center">
        <TextInput
          id="derivation-path"
          className="min-w-0 font-mono sm:flex-1"
          placeholder="m/84'/0'/0'"
          value={selected.derivationPath}
          onChange={(e) => void onPathChanged(q.selected, e.target.value)}
        />
        <div className="flex items-center gap-2">
          <Select
            label="Standard paths"
            className="min-w-0 flex-1 sm:w-[260px]"
            value={options.some((o) => o.path === selected.derivationPath) ? selected.derivationPath : null}
            placeholder="Standard paths"
            options={options.map((o) => ({ value: o.path, label: `${o.path}   ${o.label}` }))}
            onChange={(v) => void onPathChanged(q.selected, v)}
          />
          <span title="The account this key comes from. Pick a standard path or type your own." className="text-ink-2">
            <QuestionIcon size={16} />
          </span>
        </div>
      </div>
      {pathError && <span className="text-[12px] text-negative">{pathError}</span>}
      {isHeld(selected) && selected.stale && <span className="text-[12px] text-ink-2">This key derives again at this path when you press Next.</span>}
    </div>
  );

  const needsPassword = status.data?.encrypted === true;
  const descriptorValue = descText ?? descriptorPreview(q);

  return (
    <div className="-m-3 flex min-h-0 flex-1 flex-col">
      <div className="flex-1 overflow-y-auto px-4 py-6 sm:px-8 sm:py-10">
        <div className="mx-auto flex w-full max-w-[900px] flex-col gap-6">
          <div className="flex flex-col items-center gap-2 text-center sm:mb-4">
            <h1 className="text-[20px] font-semibold sm:text-[24px]">Set up your wallet</h1>
            <p className="text-[13px] text-ink-2">
              {single
                ? 'Choose how this wallet holds its keys: generate or import a seed, or watch an xpub.'
                : 'Add a key for each cosigner. Software keys hold their seed on disk and sign here; the rest are signed elsewhere.'}
            </p>
          </div>

          <Card className="flex min-w-0 flex-col gap-4 p-4">
            <h2 className="text-[15px] font-semibold sm:text-[16px]">Keys</h2>
            {!single && (
              <div className="flex flex-col gap-2">
                <label htmlFor="quorum-m" className="text-[13px]">
                  {quorumLabel(q.m, q.n)}
                </label>
                <input
                  id="quorum-m"
                  type="range"
                  min={1}
                  max={q.n}
                  step={1}
                  value={q.m}
                  onChange={(e) => update((cur) => changeQuorum(cur, Number(e.target.value), cur.n))}
                  className="w-full accent-accent"
                />
              </div>
            )}
            <div className="flex min-w-0 items-center gap-2">
              <div className="min-w-0 flex-1 overflow-x-auto">
                <div className="inline-flex gap-1 rounded-control bg-sunken p-[3px]" role="tablist" aria-label="Keys">
                  {q.keystores.map((k, i) => (
                    <button
                      key={`${i}-${k.owner}`}
                      type="button"
                      role="tab"
                      aria-selected={i === q.selected}
                      onClick={() => select(i)}
                      className={cx(
                        'flex h-8 items-center gap-1.5 rounded-small px-3 text-[13px] whitespace-nowrap',
                        i === q.selected ? 'bg-surface font-semibold' : 'text-ink-2',
                      )}
                    >
                      {isFilled(k) && <CheckIcon size={12} className="text-positive" />}
                      {k.owner}
                    </button>
                  ))}
                </div>
              </div>
              <IconButton
                label="Add a key"
                className="h-9 w-9 shrink-0"
                disabled={q.n >= maxCosigners}
                onClick={() => {
                  update(addKey);
                  setPathError(null);
                }}
              >
                <PlusIcon size={14} />
              </IconButton>
              {!isFilled(selected) && q.n > 1 && <RowMenu label="Key menu" items={keyMenu(q.selected, selected)} />}
            </div>

            {isFilled(selected) ? (
              <KeyDetails
                k={selected}
                menu={<RowMenu label="Key menu" items={keyMenu(q.selected, selected)} />}
                path={pathRow}
                onViewSeed={() => setOpen({ kind: 'seed', index: q.selected })}
                onEditXpub={(raw) => {
                  const next = replaceKey(selected, raw);
                  if (!next) {
                    setError('That does not look like an xpub');
                    return false;
                  }
                  setError(null);
                  setKeystore(q.selected, next);
                  return true;
                }}
              />
            ) : (
              <>
                {pathRow}
                <SourcePicker
                  disabled={pathError !== null || busy}
                  onSeed={(mode) => {
                    setError(null);
                    setSeedEntry({ index: q.selected, mode });
                  }}
                  onPaste={() => setOpen({ kind: 'paste', index: q.selected })}
                  onScan={() => setOpen({ kind: 'scan', index: q.selected })}
                  onFile={(text) => {
                    setError(null);
                    const k = parseKeyFile(text, q.scriptType, `Key ${q.selected + 1}`);
                    if (!k) {
                      setError('No extended public key found in that file');
                      return;
                    }
                    setKeystore(q.selected, k);
                  }}
                  onRestore={() => router.push(restoreBackupPath)}
                />
              </>
            )}
          </Card>

          {settingsOpen ? (
            <Card className="flex min-w-0 flex-col gap-4 p-4">
              <div className="flex items-start gap-3">
                <div className="min-w-0 flex-1">
                  <h2 className="text-[16px] font-semibold">Wallet Settings</h2>
                  <p className="text-[13px] text-ink-2">Advanced settings. If you don&apos;t know what these are, you can safely ignore them.</p>
                </div>
                <Button
                  variant="ghost"
                  className="h-7 px-2 text-[12px]"
                  onClick={() => {
                    setSettingsOpen(false);
                    setDescText(null);
                    setDescError(null);
                    setDescPrivate(false);
                  }}
                >
                  Close Settings
                </Button>
              </div>
              <div className="flex flex-col gap-1.5">
                <div className="flex items-center justify-between gap-2">
                  <FieldLabel htmlFor="wallet-descriptor">Descriptor</FieldLabel>
                  <FileButton
                    label="Import file"
                    accept=".txt,.json,.conf"
                    variant="ghost"
                    className="h-7 px-2 text-[12px]"
                    disabled={busy}
                    onFile={(file) => importConfig(file.text)}
                  />
                </div>
                <textarea
                  id="wallet-descriptor"
                  rows={3}
                  spellCheck={false}
                  autoComplete="off"
                  placeholder="wsh(sortedmulti(2,[fp/48'/1'/0'/2']tpub...,...))"
                  value={descriptorValue}
                  onChange={(e) => onDescriptorChanged(e.target.value)}
                  onBlur={() => {
                    if (descError === null) {
                      setDescText(null);
                    }
                  }}
                  className={descriptorArea}
                />
                {descError && (
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="text-[12px] text-negative">{descError}</span>
                    {(descPrivate || descError.startsWith('A key derives')) && (
                      <Button variant="secondary" className="h-7 px-3 text-[12px]" onClick={() => setOpen({ kind: 'import', text: descriptorValue })}>
                        Import descriptor
                      </Button>
                    )}
                  </div>
                )}
              </div>
              <div className="grid gap-3 sm:grid-cols-2">
                <div>
                  <FieldLabel>Address Type</FieldLabel>
                  <Select
                    label="Address Type"
                    value={q.scriptType}
                    options={(single ? singleScripts : multiScripts).map((v) => ({ value: v, label: addressLabel(v) }))}
                    onChange={(v) => {
                      setAddressNote(null);
                      update((cur) => changeScript(cur, v));
                    }}
                  />
                  {addressNote && <p className="mt-1.5 text-[12px] text-ink-2">{addressNote}</p>}
                </div>
                <div>
                  <FieldLabel>Provider</FieldLabel>
                  <Select<Provider>
                    label="Provider"
                    value={provider}
                    options={[
                      { value: 'electrum', label: 'Electrum' },
                      ...(coreAvailable(single, q.scriptType) && runsLocal ? [{ value: 'core' as const, label: 'Bitcoin Core' }] : []),
                    ]}
                    onChange={setProviderPick}
                  />
                </div>
              </div>
            </Card>
          ) : (
            <div className="flex justify-center">
              <Button variant="ghost" className="h-8 px-3 text-[13px]" onClick={() => setSettingsOpen(true)}>
                View Descriptor / Open Wallet Settings
              </Button>
            </div>
          )}

          {needsPassword && <div className="w-full sm:w-[300px]">{walletPassword.field}</div>}
          <InlineError>{error ?? (paths.error ? `Failed to load derivation paths: ${errorText(paths.error)}` : null)}</InlineError>
        </div>
      </div>
      <div className="shrink-0 border-t border-line px-4 py-3 sm:px-8">
        <div className="mx-auto flex max-w-[900px] items-center justify-between gap-3">
          <Button variant="secondary" onClick={() => router.push('/')}>
            ← Back
          </Button>
          <Button busy={busy} disabled={!allFilled || descError !== null} onClick={() => void next()}>
            Next
          </Button>
        </div>
      </div>

      {open?.kind === 'paste' && (
        <PasteXpubDialog
          defaultOwner={`Key ${open.index + 1}`}
          onClose={() => setOpen(null)}
          onAdd={(k) => {
            setKeystore(open.index, k);
            setOpen(null);
          }}
        />
      )}
      {open?.kind === 'scan' && (
        <ScanKeyDialog
          scriptType={q.scriptType}
          onClose={() => setOpen(null)}
          onKey={(key) => {
            setKeystore(open.index, keystoreFromUrKey(key, `Key ${open.index + 1}`, 'qr'));
            setOpen(null);
          }}
        />
      )}
      {open?.kind === 'rename' && (
        <RenameKeyDialog
          current={q.keystores[open.index].owner}
          onClose={() => setOpen(null)}
          onRename={(owner) => {
            setKeystore(open.index, { ...q.keystores[open.index], owner });
            setOpen(null);
          }}
        />
      )}
      {open?.kind === 'seed' && <ViewSeedDialog k={q.keystores[open.index]} onClose={() => setOpen(null)} />}
      {open?.kind === 'import' && <ImportDescriptorDialog initial={open.text} onClose={() => setOpen(null)} />}
      {open?.kind === 'replace' && (
        <Dialog
          title="Replace keys?"
          subtitle={`This replaces all cosigners and discards ${q.keystores.filter(isHeld).length} software key(s) whose seed is held on disk.`}
          onClose={() => setOpen(null)}
          onSubmit={() => {
            const content = open.content;
            setOpen(null);
            void applyConfig(content);
          }}
        >
          <div className="flex justify-end gap-2">
            <Button variant="ghost" onClick={() => setOpen(null)}>
              Cancel
            </Button>
            <Button type="submit">Replace</Button>
          </div>
        </Dialog>
      )}
      {created && <MultisigExportDialog made={created} onDone={() => router.push('/')} />}
    </div>
  );
}

function KeyDetails({
  k,
  menu,
  path,
  onViewSeed,
  onEditXpub,
}: {
  k: Keystore;
  menu: ReactNode;
  path: ReactNode;
  onViewSeed: () => void;
  onEditXpub: (raw: string) => boolean;
}) {
  const [editing, setEditing] = useState<string | null>(null);
  const b = badge(k);
  return (
    <div className="flex min-w-0 flex-col gap-4">
      <div className="flex flex-col gap-2">
        <div className="flex flex-wrap items-center gap-2">
          <h3 className="min-w-0 truncate text-[15px] font-semibold">{k.owner} Details</h3>
          <StatusChip tone={b.tone} label={b.label} />
          <span className="flex-1" />
          {isHeld(k) && (
            <Button variant="secondary" onClick={onViewSeed}>
              View seed
            </Button>
          )}
          {menu}
        </div>
        <p className="text-[13px] text-ink-2">This key is added to your set. Below are the details.</p>
      </div>
      {path}
      <div className="flex flex-col gap-1.5">
        <span className="text-[12px] font-semibold">xpub</span>
        {editing !== null ? (
          <form
            className="flex flex-col gap-2 sm:flex-row"
            onSubmit={(e) => {
              e.preventDefault();
              if (onEditXpub(editing)) {
                setEditing(null);
              }
            }}
          >
            <TextInput
              aria-label="Edit the xpub"
              className="min-w-0 font-mono sm:flex-1"
              autoFocus
              value={editing}
              onChange={(e) => setEditing(e.target.value)}
            />
            <div className="flex gap-2">
              <Button type="submit">Save</Button>
              <Button variant="ghost" onClick={() => setEditing(null)}>
                Cancel
              </Button>
            </div>
          </form>
        ) : (
          <div className="flex items-start gap-2">
            <span className="min-w-0 flex-1 font-mono text-[13px] break-all text-ink-2">{k.xpub}</span>
            {k.source === 'xpub' && (
              <Button variant="ghost" className="h-7 px-2 text-[12px]" onClick={() => setEditing(k.xpub)}>
                Edit
              </Button>
            )}
            <IconButton label="Copy xpub" onClick={() => void copyText(k.xpub)}>
              <CopyIcon size={14} />
            </IconButton>
          </div>
        )}
        {k.fingerprint && k.originPath && (
          <span className="text-[12px] text-ink-2">
            Origin: [{k.fingerprint}/{k.originPath}]
          </span>
        )}
      </div>
    </div>
  );
}

function SourcePicker({
  disabled,
  onSeed,
  onPaste,
  onScan,
  onFile,
  onRestore,
}: {
  disabled: boolean;
  onSeed: (mode: SeedEntryMode) => void;
  onPaste: () => void;
  onScan: () => void;
  onFile: (text: string) => void;
  onRestore: () => void;
}) {
  const camera = cameraScanSupported();
  const link = 'h-8 px-3 text-[13px]';
  return (
    <div className="flex flex-col items-stretch gap-4 pt-2 sm:items-center">
      <div className="flex flex-wrap gap-2 sm:justify-center sm:gap-4">
        <Button className="flex-1 sm:w-[220px] sm:flex-none" disabled={disabled} onClick={() => onSeed('generate')}>
          Generate new seed
        </Button>
        <Button variant="secondary" className="flex-1 sm:w-[220px] sm:flex-none" disabled={disabled} onClick={() => onSeed('import')}>
          Paste seed phrase
        </Button>
      </div>
      <div className="flex flex-wrap items-center gap-1 sm:justify-center">
        <Button variant="ghost" className={link} onClick={onPaste}>
          xPub/ Watch Only
        </Button>
        <FileButton label="Import file" accept=".json,.conf,.txt" variant="ghost" className={link} onFile={(f) => onFile(f.text)} />
        <Button variant="ghost" className={link} disabled={!camera} onClick={onScan}>
          Scan QR
        </Button>
        <Button variant="ghost" className={link} onClick={onRestore}>
          Restore backup
        </Button>
      </div>
      {!camera && <span className="text-[12px] text-ink-2 sm:text-center">Camera not available here</span>}
    </div>
  );
}

function PasteXpubDialog({ defaultOwner, onClose, onAdd }: { defaultOwner: string; onClose: () => void; onAdd: (k: Keystore) => void }) {
  const [owner, setOwner] = useState(defaultOwner);
  const [key, setKey] = useState('');
  const [error, setError] = useState<string | null>(null);
  return (
    <Dialog
      title="Paste extended public key"
      subtitle="An xpub / Zpub, or the full [fingerprint/origin]xpub form"
      onClose={onClose}
      onSubmit={() => {
        const k = keystoreFromRaw(key, owner.trim(), 'xpub');
        if (!k) {
          setError('That is not a valid extended public key');
          return;
        }
        onAdd(k);
      }}
    >
      <div>
        <FieldLabel htmlFor="paste-owner">Owner name</FieldLabel>
        <TextInput id="paste-owner" placeholder="Cosigner name" value={owner} onChange={(e) => setOwner(e.target.value)} />
      </div>
      <div>
        <div className="mb-2 flex items-center justify-between gap-2">
          <FieldLabel htmlFor="paste-key">Extended public key</FieldLabel>
          <Button
            variant="ghost"
            className="h-7 px-2 text-[12px]"
            onClick={() =>
              void navigator.clipboard
                .readText()
                .then((t) => setKey(t.trim()))
                .catch((err: unknown) => setError(err instanceof Error ? err.message : String(err)))
            }
          >
            Paste
          </Button>
        </div>
        <textarea
          id="paste-key"
          rows={3}
          spellCheck={false}
          autoComplete="off"
          placeholder="[d34db33f/48'/1'/0'/2']tpub...  or  tpub..."
          value={key}
          onChange={(e) => {
            setKey(e.target.value);
            setError(null);
          }}
          className={descriptorArea}
        />
      </div>
      <InlineError>{error}</InlineError>
      <div className="flex justify-end gap-2">
        <Button variant="ghost" onClick={onClose}>
          Cancel
        </Button>
        <Button type="submit">Add</Button>
      </div>
    </Dialog>
  );
}

function ScanKeyDialog({ scriptType, onClose, onKey }: { scriptType: string; onClose: () => void; onKey: (k: UrKey) => void }) {
  return (
    <Dialog title="Scan key QR" onClose={onClose} onSubmit={onClose} className="w-[420px]">
      <UrScanner<UrKey> scan={(decoder, raw) => scanKeyFrame(decoder, raw, scriptType)} newDecoder={() => new UrDecoder(null)} onComplete={onKey} />
      <div className="flex justify-end">
        <Button variant="ghost" onClick={onClose}>
          Cancel
        </Button>
      </div>
    </Dialog>
  );
}

function RenameKeyDialog({ current, onClose, onRename }: { current: string; onClose: () => void; onRename: (name: string) => void }) {
  const [name, setName] = useState(current);
  return (
    <Dialog
      title="Rename key"
      className="w-[440px]"
      onClose={onClose}
      onSubmit={() => {
        if (name.trim() !== '') {
          onRename(name.trim());
        }
      }}
    >
      <TextInput aria-label="Key name" placeholder="Key name" autoFocus value={name} onChange={(e) => setName(e.target.value)} />
      <Button type="submit" disabled={name.trim() === ''}>
        Rename
      </Button>
    </Dialog>
  );
}

function ViewSeedDialog({ k, onClose }: { k: Keystore; onClose: () => void }) {
  return (
    <Dialog title={`${k.owner} seed`} subtitle="Anyone with these words can spend from this key." onClose={onClose} onSubmit={onClose}>
      <div className="rounded-control bg-sunken p-3 font-mono text-[13px] break-words">{k.mnemonic}</div>
      <div className="flex justify-end gap-2">
        <Button variant="secondary" onClick={() => void copyText(k.mnemonic ?? '')}>
          Copy
        </Button>
        <Button type="submit">Close</Button>
      </div>
    </Dialog>
  );
}

function ExportField({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex flex-col gap-1">
      <div className="flex items-center justify-between gap-2">
        <span className="text-[13px] text-ink-2">{label}</span>
        <Button variant="ghost" className="h-7 px-2 text-[12px]" aria-label={`Copy ${label}`} onClick={() => void copyText(value)}>
          Copy
        </Button>
      </div>
      <pre className="rounded-control bg-sunken p-2.5 font-mono text-[12px] break-all whitespace-pre-wrap text-ink-2">{value}</pre>
    </div>
  );
}

/** Shows the descriptors of a new multisig wallet, to back up or to watch in Bitcoin Core. */
export function MultisigExportDialog({ made, onDone }: { made: CreatedMultisig; onDone: () => void }) {
  return (
    <Dialog
      title="Multisig wallet created"
      subtitle="Back up these descriptors. Paste the command into Bitcoin Core to watch this wallet there."
      closable={false}
      onClose={onDone}
      onSubmit={onDone}
      className="w-[640px]"
    >
      <ExportField label="Receive descriptor" value={made.created.receiveDescriptor} />
      <ExportField label="Change descriptor" value={made.created.changeDescriptor} />
      <ExportField label="Bitcoin Core import" value={coreImportCommand(made.created)} />
      {made.coldcard && (
        <>
          <ExportField label="Coldcard multisig setup" value={made.coldcard} />
          <p className="text-[12px] text-ink-2">
            Save this and import it on the Coldcard once (Settings → Multisig Wallets → Import). Required before the Coldcard will sign.
          </p>
          <div>
            <Button variant="secondary" onClick={() => downloadFile('multisig-coldcard.txt', made.coldcard ?? '', 'text/plain')}>
              Save Coldcard file
            </Button>
          </div>
        </>
      )}
      <div className="flex justify-end">
        <Button type="submit">Done</Button>
      </div>
    </Dialog>
  );
}
