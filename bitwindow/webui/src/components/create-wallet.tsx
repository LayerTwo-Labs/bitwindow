'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { type ReactNode, useEffect, useRef, useState } from 'react';
import { WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { Dialog } from '@/components/dialog';
import { ImportDescriptorStep } from '@/components/import-descriptor';
import { StepLayer } from '@/components/modern/layer';
import { errorText } from '@/components/l1-overview';
import { MnemonicGrid } from '@/components/mnemonic-grid';
import { Field, FieldButton, Fields, SavedRow, Select } from '@/components/modern/field';
import { FileRow } from '@/components/modern/file-row';
import { Panel, useBack } from '@/components/modern/page';
import { Button, Link, RoundButton, Row, ValueRow } from '@/components/modern/parts';
import { Step } from '@/components/modern/step';
import { cameraScanSupported, UrScanner } from '@/components/ur-scanner';
import { Button as ClassicButton, copyText, Menu } from '@/components/ui';
import { type SeedEntryMode, WalletBackupPage } from '@/components/wallet-backup';
import { downloadFile } from '@/lib/csv';
import { holdsPrivateKey, parseDescriptor } from '@/lib/descriptor';
import { usePhone } from '@/lib/phone';
import { useNodeMode, useWallets, useWalletStatus } from '@/lib/queries';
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
  removeKey,
  replaceKey,
  runsLocalBackends,
  singleScripts,
} from '@/lib/wallet-create';

export const createWalletPath = '/wallet/create';
export const restoreBackupPath = '/settings?section=wallet&page=restore';

type SetupStep = 'home' | 'watch' | 'wallet' | 'multisig' | 'key' | 'settings';

type Open = { kind: 'paste' | 'seed'; index: number } | { kind: 'scan'; index: number } | { kind: 'import'; text: string };

const pathHelp = 'The account this key comes from. Pick a standard path or type your own.';

const addressLabel = (s: string) => addressTypes[s] ?? s;

function badgeLabel(k: Keystore): string {
  return isHeld(k) ? 'On disk (can sign)' : 'Watch-only';
}

/** Sets up a wallet over one key or many: seeds, watched xpubs, files and QR codes. More than one key makes it multisig. */
export function CreateWalletPage() {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const router = useRouter();
  const wallets = useWallets();
  const nodeMode = useNodeMode();

  const [q, setQ] = useState<Quorum>({ m: 1, n: 1, scriptType: 'wpkh', keystores: [emptyKeystore(0)], selected: 0 });
  const qRef = useRef(q);
  qRef.current = q;
  const [step, setStep] = useState<SetupStep>('home');
  const [ask, setAsk] = useState<{ held: number; then: () => void; cancel?: () => void } | null>(null);
  const goBack = useBack();
  const phone = usePhone();
  const walletStatus = useWalletStatus();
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

  const derive = (k: Keystore, index: number, cur: Quorum) =>
    wallet.deriveKeystore(
      {
        mnemonic: k.mnemonic ?? '',
        passphrase: k.passphrase ?? '',
        scriptType: cur.n === 1 ? hotScriptType(cur.scriptType) : cur.scriptType,
        multisig: cur.n !== 1,
        account: index,
        derivationPath: k.derivationPath,
      },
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

  /** Runs then, after the user agrees to drop the keys whose seed is on disk. */
  const confirmReplace = (then: () => void, cancel?: () => void) => {
    const held = qRef.current.keystores.filter(isHeld).length;
    if (held === 0) {
      then();
      return;
    }
    setAsk({ held, then, cancel });
  };

  const importConfig = (content: string) => {
    confirmReplace(() => void applyConfig(content));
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
    setBusy(true);
    const cur = q;
    const keystores = cur.keystores.slice();
    try {
      for (let i = 0; i < keystores.length; i++) {
        const k = keystores[i];
        if (!isHeld(k) || !k.stale) {
          continue;
        }
        const d = await derive(k, i, cur);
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
    const opts = { taken: (wallets.data?.wallets ?? []).map((w) => w.name), provider };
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


  const copy = async (text: string) => {
    try {
      await copyText(text);
    } catch (err) {
      setError(`Could not copy: ${err instanceof Error ? err.message : String(err)}`);
    }
  };

  /** The step that shows the whole wallet. */
  const walletStep = (): SetupStep => (qRef.current.n === 1 && step !== 'key' ? 'wallet' : 'multisig');

  const fill = (index: number, k: Keystore) => {
    setKeystore(index, k);
    setStep(walletStep());
  };

  /** Starts with one empty key, then runs then. With the seeds kept, shows the keys. */
  const startSingle = (then: () => void) =>
    confirmReplace(
      () => {
        setError(null);
        setAddressNote(null);
        setPathError(null);
        update(() => ({ m: 1, n: 1, scriptType: 'wpkh', keystores: [emptyKeystore(0)], selected: 0 }));
        then();
      },
      () => setStep(qRef.current.n === 1 && qRef.current.keystores.every(isFilled) ? 'wallet' : 'multisig'),
    );

  const back = () => {
    if (step === 'home') {
      goBack();
      return;
    }
    if (step === 'settings') {
      setDescText(null);
      setDescError(null);
      setDescPrivate(false);
    }
    setStep(step === 'key' ? 'multisig' : step === 'settings' ? (single && allFilled ? 'wallet' : 'multisig') : 'home');
  };

  if (open?.kind === 'seed') {
    const k = q.keystores[open.index];
    return (
      <Step
        title={`${k.owner} Seed`}
        text="Anyone with these words can spend from this key."
        onBack={() => setOpen(null)}
        actions={<RoundButton icon="copy" label="Copy" onCard onClick={() => void copy(k.mnemonic ?? '')} />}
        error={error}
        buttons={<Button label="Close" onClick={() => setOpen(null)} />}
      >
        <MnemonicGrid words={(k.mnemonic ?? '').split(' ')} />
      </Step>
    );
  }

  if (open?.kind === 'paste') {
    return (
      <PasteXpubStep
        defaultOwner={`Key ${open.index + 1}`}
        onBack={() => setOpen(null)}
        onAdd={(k) => {
          setOpen(null);
          fill(open.index, k);
        }}
      />
    );
  }

  if (created) {
    return <MultisigExportStep made={created} onDone={() => router.push('/')} />;
  }

  const panel = ask && (
    <Panel
      title="Replace Keys?"
      onClose={() => {
        setAsk(null);
        ask.cancel?.();
      }}
      footer={
        <Button
          label="Replace"
          destructive
          onClick={() => {
            setAsk(null);
            ask.then();
          }}
        />
      }
    >
      <p className="text-[16px] leading-[1.25]">
        {`This replaces all cosigners and discards ${ask.held} software key${ask.held === 1 ? '' : 's'} whose seed is held on disk.`}
      </p>
    </Panel>
  );

  const shownError = error ?? (paths.error ? `Failed to load derivation paths: ${errorText(paths.error)}` : null);
  const options = paths.data?.options ?? [];
  const pathField = (
    <Field
      label="Derivation Path"
      placeholder="m/84'/0'/0'"
      value={selected.derivationPath}
      onChange={(v) => void onPathChanged(q.selected, v)}
      detail={pathHelp}
      error={pathError}
      trailing={
        <Menu
          items={options.map((o) => ({
            label: `${o.path}   ${o.label}`,
            checked: o.path === selected.derivationPath,
            onSelect: () => void onPathChanged(q.selected, o.path),
          }))}
          trigger={(toggle) => <FieldButton icon="chevronDown" label="Standard Paths" onClick={toggle} />}
        />
      }
    />
  );

  const addressType = (
    <Select
      label="Address Type"
      options={(single ? singleScripts : multiScripts).map((v) => ({ value: v, label: addressLabel(v) }))}
      selected={q.scriptType}
      detail={addressNote}
      onChange={(v) => {
        setAddressNote(null);
        update((cur) => changeScript(cur, v));
      }}
    />
  );

  const fileError = (message: string) => setError(message);
  const publicKeyRows = (index: number) => {
    const camera = cameraScanSupported();
    return (
      <>
        <Row
          icon="clipboardPaste"
          title="xPub / Watch-Only"
          subtitle="Paste an extended public key"
          onClick={() => setOpen({ kind: 'paste', index })}
        />
        <FileRow
          icon="upload"
          title="Import File"
          subtitle="The key file of another wallet"
          accept=".json,.conf,.txt"
          onError={fileError}
          onFile={(file) => {
            setError(null);
            const k = parseKeyFile(file.text, q.scriptType, `Key ${index + 1}`);
            if (!k) {
              setError('No extended public key found in that file');
              return;
            }
            fill(index, k);
          }}
        />
        <Row
          icon="qrCode"
          title="Scan QR"
          subtitle={camera ? 'With the camera' : 'Camera not available here'}
          onClick={camera ? () => setOpen({ kind: 'scan', index }) : null}
        />
      </>
    );
  };

  const keyFacts = (index: number, k: Keystore) => (
    <>
      <SavedRow
        label="Key Name"
        placeholder="Key name"
        value={k.owner}
        onSave={async (name) => {
          if (name === '') {
            throw new Error('Enter a name');
          }
          setKeystore(index, { ...k, owner: name });
        }}
      />
      {k.source === 'xpub' && (
        <SavedRow
          icon="key"
          label="xPub"
          placeholder="xpub"
          value={k.xpub}
          onSave={async (raw) => {
            const next = replaceKey(k, raw);
            if (!next) {
              throw new Error('That does not look like an xpub');
            }
            setKeystore(index, next);
          }}
        />
      )}
      <Row
        icon="copy"
        title="Copy xPub"
        subtitle={k.source === 'xpub' ? undefined : k.xpub}
        trailing={<span />}
        onClick={() => void copy(k.xpub)}
      />
      {isHeld(k) && (
        <Row icon="eye" title="View Seed" subtitle="The words of this key" onClick={() => setOpen({ kind: 'seed', index })} />
      )}
      <div className="pt-2">{pathField}</div>
      {k.fingerprint && k.originPath && (
        <div className="pt-2">
          <ValueRow label="Origin" value={`[${k.fingerprint}/${k.originPath}]`} />
        </div>
      )}
      <div className="h-2" />
    </>
  );

  const settingsRow = (
    <Row
      icon="settings"
      title="Wallet Settings"
      subtitle="Descriptor, address type and provider"
      onClick={() => setStep('settings')}
    />
  );

  const createButton = (
    <Button
      label="Create Wallet"
      loading={busy}
      onClick={allFilled && descError === null ? () => void next() : null}
    />
  );

  const seed = (index: number, mode: SeedEntryMode) => {
    setError(null);
    setSeedEntry({ index, mode });
  };

  let shown: ReactNode;
  if (seedEntry) {
    const { index, mode } = seedEntry;
    shown = (
      <WalletBackupPage
        mode={mode}
        onBack={() => setSeedEntry(null)}
        onSeed={async (seed) => {
          const cur = qRef.current;
          const slot = cur.keystores[index];
          const d = await derive({ ...slot, mnemonic: seed.mnemonic, passphrase: seed.passphrase }, index, cur);
          setSeedEntry(null);
          fill(index, {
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
        }}
      />
    );
  } else if (step === 'home') {
    const first = walletStatus.data?.state === WalletState.NO_WALLET;
    shown = (
      <Step title={first ? 'Set Up Your Wallet' : 'Add a Wallet'} onBack={back} busy={busy} error={shownError} panel={panel}>
        <Row
          icon="plus"
          title="Create a Wallet"
          subtitle={`New seed phrase on this ${phone ? 'phone' : 'computer'}`}
          onClick={() => startSingle(() => seed(0, 'generate'))}
        />
        <Row
          icon="arrowDown"
          title="Paste a Seed Phrase"
          subtitle="12 or 24 words"
          onClick={() => startSingle(() => seed(0, 'import'))}
        />
        <Row
          icon="wallet"
          title="Restore from Backup"
          subtitle="A BitWindow backup file"
          onClick={() => router.push(restoreBackupPath)}
        />
        <Row
          icon="layers"
          title="Multisig"
          subtitle="Several keys control the coins"
          onClick={() => {
            if (single) {
              update(addKey);
              setPathError(null);
            }
            setStep('multisig');
          }}
        />
        <Row
          icon="eye"
          title="Watch-Only"
          subtitle="An xpub or a descriptor"
          onClick={() => startSingle(() => setStep('watch'))}
        />
      </Step>
    );
  } else if (step === 'watch') {
    shown = (
      <Step
        title="Watch-Only"
        text="The wallet shows the coins of the key. It cannot spend them."
        onBack={back}
        busy={busy}
        error={shownError}
        panel={panel}
      >
        {publicKeyRows(0)}
        <Row
          icon="fileText"
          title="Import Descriptor"
          subtitle="Paste a descriptor, or a file with one"
          onClick={() => setOpen({ kind: 'import', text: '' })}
        />
        <div className="pt-3">{addressType}</div>
      </Step>
    );
  } else if (step === 'wallet') {
    shown = (
      <Step
        title="Check Your Wallet"
        text={badgeLabel(q.keystores[0])}
        onBack={back}
        busy={busy}
        error={shownError}
        buttons={createButton}
        panel={panel}
      >
        {keyFacts(0, q.keystores[0])}
        {settingsRow}
      </Step>
    );
  } else if (step === 'multisig') {
    shown = (
      <Step
        title="Multisig"
        text="Add a key for each cosigner. Software keys hold their seed on disk and sign here; the rest are signed elsewhere."
        onBack={back}
        busy={busy}
        error={shownError}
        buttons={createButton}
        panel={panel}
      >
        <Select
          label="Signatures to Move Funds"
          options={Array.from({ length: q.n }, (_, i) => ({ value: i + 1, label: `${i + 1} of ${q.n}` }))}
          selected={q.m}
          onChange={(m) => update((cur) => changeQuorum(cur, m, cur.n))}
        />
        <div className="h-2" />
        {q.keystores.map((k, i) => (
          <Row
            // biome-ignore lint/suspicious/noArrayIndexKey: a key keeps its place in the list.
            key={i}
            icon={isFilled(k) ? 'check' : 'key'}
            title={k.owner}
            subtitle={isFilled(k) ? badgeLabel(k) : 'No key yet'}
            onClick={() => {
              select(i);
              setStep('key');
            }}
          />
        ))}
        <Row
          icon="plus"
          title="Add a Key"
          trailing={<span />}
          onClick={
            q.n >= maxCosigners
              ? null
              : () => {
                  update(addKey);
                  setPathError(null);
                }
          }
        />
        {settingsRow}
      </Step>
    );
  } else if (step === 'key') {
    const index = q.selected;
    const deleteRow = (
      <Row
        icon="trash"
        title="Delete Key"
        titleClassName="text-negative"
        trailing={<span />}
        onClick={
          q.n > 1
            ? () => {
                update((cur) => removeKey(cur, index));
                setPathError(null);
                setStep('multisig');
              }
            : null
        }
      />
    );
    const ready = pathError === null && !busy;
    shown = isFilled(selected) ? (
      <Step title={selected.owner} text={badgeLabel(selected)} onBack={back} busy={busy} error={shownError} panel={panel}>
        {keyFacts(index, selected)}
        {deleteRow}
      </Step>
    ) : (
      <Step title={selected.owner} onBack={back} busy={busy} error={shownError} panel={panel}>
        <Row icon="plus" title="Generate New Seed" onClick={ready ? () => seed(index, 'generate') : null} />
        <Row icon="arrowDown" title="Paste Seed Phrase" onClick={ready ? () => seed(index, 'import') : null} />
        {publicKeyRows(index)}
        {deleteRow}
        <div className="pt-2">{pathField}</div>
      </Step>
    );
  } else {
    const descriptorValue = descText ?? descriptorPreview(q);
    shown = (
      <Step
        title="Wallet Settings"
        text="Advanced settings. If you don't know what these are, you can safely ignore them."
        onBack={back}
        busy={busy}
        error={shownError}
        panel={panel}
      >
        <Fields>
          <Field
            label="Descriptor"
            placeholder="wsh(sortedmulti(2,[fp/48'/1'/0'/2']tpub...,...))"
            lines={4}
            value={descriptorValue}
            error={descError}
            onChange={onDescriptorChanged}
          />
          {addressType}
          <Select<Provider>
            label="Provider"
            options={[
              { value: 'electrum', label: 'Electrum' },
              ...(coreAvailable(single, q.scriptType) && runsLocal ? [{ value: 'core' as const, label: 'Bitcoin Core' }] : []),
            ]}
            selected={provider}
            onChange={coreAvailable(single, q.scriptType) && runsLocal ? setProviderPick : null}
          />
        </Fields>
        <div className="h-2" />
        {descError !== null && (descPrivate || descError.startsWith('A key derives')) && (
          <Row
            icon="fileText"
            title="Import Descriptor"
            subtitle="Watch or spend with this descriptor"
            onClick={() => setOpen({ kind: 'import', text: descriptorValue })}
          />
        )}
        <FileRow
          icon="upload"
          title="Import File"
          subtitle="A multisig config of another wallet"
          accept=".txt,.json,.conf"
          disabled={busy}
          onError={fileError}
          onFile={(file) => importConfig(file.text)}
        />
      </Step>
    );
  }

  return (
    <>
      {shown}
      {open?.kind === 'scan' && (
        <ScanKeyDialog
          scriptType={q.scriptType}
          onClose={() => setOpen(null)}
          onKey={(key) => {
            setOpen(null);
            fill(open.index, keystoreFromUrKey(key, `Key ${open.index + 1}`, 'qr'));
          }}
        />
      )}
      {open?.kind === 'import' && (
        <StepLayer>
          <ImportDescriptorStep initial={open.text} onClose={() => setOpen(null)} />
        </StepLayer>
      )}
    </>
  );
}

function PasteXpubStep({ defaultOwner, onBack, onAdd }: { defaultOwner: string; onBack: () => void; onAdd: (k: Keystore) => void }) {
  const [owner, setOwner] = useState(defaultOwner);
  const [key, setKey] = useState('');
  const [error, setError] = useState<string | null>(null);
  const add = () => {
    const k = keystoreFromRaw(key, owner.trim(), 'xpub');
    if (!k) {
      setError('That is not a valid extended public key');
      return;
    }
    onAdd(k);
  };
  const paste = async () => {
    try {
      setKey((await navigator.clipboard.readText()).trim());
      setError(null);
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    }
  };
  return (
    <Step
      title="Paste Extended Public Key"
      text="An xpub / Zpub, or the full [fingerprint/origin]xpub form"
      onBack={onBack}
      buttons={<Button label="Add" onClick={add} />}
    >
      <Fields>
        <Field label="Owner Name" placeholder="Cosigner name" value={owner} onChange={setOwner} />
        <Field
          label="Extended Public Key"
          placeholder="[d34db33f/48'/1'/0'/2']tpub...  or  tpub..."
          lines={4}
          value={key}
          onChange={(v) => {
            setKey(v);
            setError(null);
          }}
          error={error}
          trailing={<Link label="Paste" onClick={() => void paste()} />}
        />
      </Fields>
    </Step>
  );
}

function ScanKeyDialog({ scriptType, onClose, onKey }: { scriptType: string; onClose: () => void; onKey: (k: UrKey) => void }) {
  return (
    <Dialog title="Scan key QR" onClose={onClose} onSubmit={onClose} className="w-[420px]">
      <UrScanner<UrKey> scan={(decoder, raw) => scanKeyFrame(decoder, raw, scriptType)} newDecoder={() => new UrDecoder(null)} onComplete={onKey} />
      <div className="flex justify-end">
        <ClassicButton variant="ghost" onClick={onClose}>
          Cancel
        </ClassicButton>
      </div>
    </Dialog>
  );
}

function ExportValue({ label, value }: { label: string; value: string }) {
  const [error, setError] = useState<string | null>(null);
  const copy = async () => {
    setError(null);
    try {
      await copyText(value);
    } catch (err) {
      setError(`Could not copy: ${err instanceof Error ? err.message : String(err)}`);
    }
  };
  return (
    <div className="flex flex-col gap-1 pb-4">
      <div className="flex items-center gap-3">
        <span className="min-w-0 flex-1 text-[14px] text-ink-2">{label}</span>
        <Link label="Copy" onClick={() => void copy()} />
      </div>
      <div className="text-[14px] leading-[1.25] break-all whitespace-pre-wrap">{value}</div>
      {error && <div className="text-[14px] text-negative">{error}</div>}
    </div>
  );
}

/** The descriptors of a new multisig wallet, to back up or to watch in Bitcoin Core. */
function MultisigExportStep({ made, onDone }: { made: CreatedMultisig; onDone: () => void }) {
  const coldcard = made.coldcard;
  return (
    <Step
      title="Multisig Wallet Created"
      done
      text="Back up these descriptors. Paste the command into Bitcoin Core to watch this wallet there."
      buttons={<Button label="Done" onClick={onDone} />}
    >
      <ExportValue label="Receive Descriptor" value={made.created.receiveDescriptor} />
      <ExportValue label="Change Descriptor" value={made.created.changeDescriptor} />
      <ExportValue label="Bitcoin Core Import" value={coreImportCommand(made.created)} />
      {coldcard && (
        <>
          <ExportValue label="Coldcard Multisig Setup" value={coldcard} />
          <Row
            icon="download"
            title="Save Coldcard File"
            trailing={<span />}
            onClick={() => downloadFile('multisig-coldcard.txt', coldcard, 'text/plain')}
          />
          <p className="text-[14px] leading-[1.25]">
            Save this and import it on the Coldcard once (Settings → Multisig Wallets → Import). Required before the Coldcard will sign.
          </p>
        </>
      )}
    </Step>
  );
}
