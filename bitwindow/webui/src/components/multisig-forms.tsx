'use client';

import { create } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { useEffect, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Field, FieldButton, FieldPair, Fields, Labelled, Select } from '@/components/modern/field';
import { useFilePicker } from '@/components/modern/file-pick';
import { Panel } from '@/components/modern/page';
import {
  BigValue,
  Button,
  ChoiceRow,
  Empty,
  FormError,
  GroupTitle,
  Link,
  Note,
  Row,
  SkeletonRows,
  Spinner,
  ValueRow,
} from '@/components/modern/parts';
import { Qr } from '@/components/modern/qr';
import { copyText } from '@/components/ui';
import { MiscService } from '@/gen/misc/v1/misc_pb';
import {
  AddressInfoSchema,
  type MultisigGroup,
  MultisigGroupSchema,
  MultisigKeySchema,
  type MultisigTransaction,
  MultisigTransactionSchema,
  TxStatus,
  TxType,
} from '@/gen/multisig/v1/multisig_pb';
import { downloadFile } from '@/lib/csv';
import { middleEllipsis } from '@/lib/explorer';
import { coinInputText, parseCoin } from '@/lib/format';
import {
  btc,
  changeIndexes,
  coinType,
  type DecodedPsbt,
  decodeIndexedGroup,
  groupData,
  groupFromData,
  groupIdFor,
  heldInputs,
  isValidXpub,
  isWalletGeneratedPath,
  keyFileJson,
  loungeGroup,
  type PsbtImport,
  parameterError,
  parseKeyFile,
  parsePsbtExport,
  spendableCoins,
  transactionIdFor,
  uniqueKeyName,
  withWalletKeys,
  xpubPrefix,
} from '@/lib/multisig';
import {
  coreCall,
  type GroupView,
  type MultisigClients,
  recordPsbt,
  signedKeys,
  storedTransaction,
  useMultisigClients,
} from '@/lib/multisig-queries';
import { notifications } from '@/lib/notifications';
import { useNetwork, useWallets } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';
import { useMoney, useMoneyOf } from '@/lib/unit';

const feeNote = 'The fee comes from change. If you spend the full balance, it comes from the payment.';
const importTxidNote =
  'This will scan the transaction for OP_RETURN data containing multisig configuration. If the data was encrypted, it cannot be imported this way. Only unencrypted (base64 encoded) multisig data can be imported.';
const keyInstructions =
  '1. Give your key a meaningful name above\n2. Share this information with other multisig participants\n3. Use the derivation path when creating the multisig wallet\n4. Each participant needs their own unique key and path\n5. Keep your private keys secure - never share them!';

function useWalletId(): string {
  return useWallets().data?.activeWalletId ?? '';
}

/** Shows a toast with no body text. */
export function toast(title: string, kind: 'info' | 'success' | 'error' = 'info') {
  notifications.add({ title, content: '', kind });
}

/** Copies value, and shows a toast. */
export function copyValue(label: string, value: string) {
  copyText(value).then(
    () => toast(`${label} copied to clipboard`),
    (err: unknown) => toast(errorText(err), 'error'),
  );
}

async function pasteText(): Promise<string> {
  if (!navigator.clipboard?.readText) {
    throw new Error('the browser gives no clipboard access');
  }
  return (await navigator.clipboard.readText()).trim();
}

const digits = (text: string) => text.replace(/\D/g, '');

type DraftKey = {
  owner: string;
  xpub: string;
  path: string;
  fingerprint: string;
  originPath: string;
  isWallet: boolean;
};

type GroupStep = { kind: 'home' } | { kind: 'key' } | { kind: 'store' } | { kind: 'details'; key: DraftKey };

/** Makes a multisig group: its name, its key counts and its keys. */
export function NewGroupPanel({
  groups,
  onClose,
  onDone,
}: {
  groups: MultisigGroup[];
  onClose: () => void;
  onDone: () => void;
}) {
  const clients = useMultisigClients();
  const walletId = useWalletId();
  const network = useNetwork();
  const [step, setStep] = useState<GroupStep>({ kind: 'home' });
  const [started, setStarted] = useState(false);
  const [name, setName] = useState('');
  const [mText, setM] = useState('2');
  const [nText, setN] = useState('2');
  const [noBroadcast, setNoBroadcast] = useState(false);
  const [nameError, setNameError] = useState<string | null>(null);
  const [keys, setKeys] = useState<DraftKey[]>([]);
  const [owner, setOwner] = useState('');
  const [path, setPath] = useState('');
  const [xpub, setXpub] = useState('');
  const [fingerprint, setFingerprint] = useState('');
  const [generated, setGenerated] = useState(false);
  const [importedOrigin, setImportedOrigin] = useState<string | null>(null);
  const [used] = useState(() => new Set<number>());
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const m = Number(mText) || 0;
  const n = Number(nText) || 0;
  const paramError = nameError ?? parameterError(mText, nText);
  const canProceed = name !== '' && m > 0 && n > 0 && m <= n && paramError === null;
  const full = keys.length >= n;
  const canSaveKey = owner !== '' && xpub !== '' && path !== '' && keys.length < n;
  const canSave = keys.length === n;

  const goHome = () => {
    setError(null);
    setStep({ kind: 'home' });
  };

  const generate = async (keyOwner: string) => {
    setError(null);
    if (keyOwner === '' || walletId === '') {
      return;
    }
    setBusy(true);
    try {
      const next = await clients.store.getNextAccountIndex({ additionalUsedIndices: [...used] });
      used.add(next.nextIndex);
      const keyPath = `m/84'/${coinType(network.id)}/${next.nextIndex}'`;
      const derived = await clients.lounge.deriveWalletKey({ walletId, derivationPath: keyPath });
      setXpub(derived.xpub);
      setPath(keyPath);
      setFingerprint(derived.fingerprint);
      setOwner(uniqueKeyName(keys.map((k) => k.owner)));
      setGenerated(true);
    } catch (err) {
      setError(`Failed to generate xPub: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  const nameIsFree = () => {
    if (groups.some((g) => g.name.toLowerCase() === name.trim().toLowerCase())) {
      setNameError('A multisig group with this name already exists');
      return false;
    }
    return true;
  };

  const startKeys = async () => {
    if (!canProceed || !nameIsFree()) {
      return;
    }
    setStep({ kind: 'key' });
    if (!started) {
      setStarted(true);
      used.clear();
      const first = uniqueKeyName(keys.map((k) => k.owner));
      setOwner(first);
      setPath("m/84'/1'/0'/0/0");
      await generate(first);
      return;
    }
    if (owner === '' || path === '') {
      setOwner(uniqueKeyName(keys.map((k) => k.owner), 'ExtKey'));
      setXpub('');
      setFingerprint('');
      setPath(`m/84'/${coinType(network.id)}/0'`);
    }
  };

  const paste = async () => {
    try {
      const text = await pasteText();
      if (!isValidXpub(text, network.id)) {
        setError(`Invalid xPub format. Expected valid ${xpubPrefix(network.id)} format.`);
        return;
      }
      setXpub(text);
      if (!path.includes("8000'")) {
        setFingerprint('');
      }
      setGenerated(false);
      setError(null);
    } catch (err) {
      setError(`Failed to paste from clipboard: ${errorText(err)}`);
    }
  };

  const importKey = (text: string) => {
    try {
      const key = parseKeyFile(text);
      setOwner(key.owner);
      setXpub(key.xpub);
      setPath(key.path);
      setFingerprint(key.fingerprint);
      setImportedOrigin(key.originPath);
      setGenerated(false);
      setError(null);
    } catch (err) {
      setError(`Failed to import key: ${errorText(err)}`);
    }
  };
  const keyFile = useFilePicker(
    (file) => void file.text().then(importKey, (err) => setError(`Failed to import key: ${errorText(err)}`)),
    'Import Key',
    '.json,.conf',
  );

  const saveKey = () => {
    if (!canSaveKey) {
      return;
    }
    if (keys.some((k) => k.owner === owner)) {
      setError(`Key owner name "${owner}" is already used. Each key must have a unique owner name.`);
      return;
    }
    if (keys.some((k) => k.xpub === xpub)) {
      setError('This xPub has already been added');
      return;
    }
    if (!isValidXpub(xpub, network.id)) {
      setError('Invalid xPub format');
      return;
    }
    if (generated && !isWalletGeneratedPath(path)) {
      setError('Invalid wallet key: path does not match wallet generation pattern');
      return;
    }
    const originPath = generated ? (path.startsWith('m/') ? path.slice(2) : path) : (importedOrigin ?? '');
    const added = [...keys, { owner, xpub, path, fingerprint, originPath, isWallet: generated }];
    setKeys(added);
    if (added.length < n) {
      setOwner(uniqueKeyName(added.map((k) => k.owner), 'ExtKey'));
      setPath(`m/84'/${coinType(network.id)}/0'`);
    } else {
      setOwner('');
      setPath('');
    }
    setXpub('');
    setFingerprint('');
    setGenerated(false);
    setImportedOrigin(null);
    goHome();
  };

  const save = async () => {
    if (!canProceed || !nameIsFree() || !canSave) {
      return;
    }
    const sorted = [...keys].sort((a, b) => (a.xpub < b.xpub ? -1 : a.xpub > b.xpub ? 1 : 0));
    const id = groupIdFor(sorted.map((k) => k.xpub));
    if (groups.some((g) => g.id === id)) {
      setError('A multisig group with these keys already exists');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      let group = create(MultisigGroupSchema, {
        id,
        name,
        n,
        m,
        created: BigInt(Date.now()),
        watchWalletName: `multisig_${id}`,
        keys: sorted.map((k) =>
          create(MultisigKeySchema, {
            owner: k.owner,
            xpub: k.xpub,
            derivationPath: k.path,
            fingerprint: k.fingerprint,
            originPath: k.originPath,
            isWallet: k.isWallet,
          }),
        ),
      });
      let descriptors: { receiveDescriptor: string; changeDescriptor: string };
      try {
        descriptors = await clients.lounge.buildDescriptors({ group: loungeGroup(group) });
      } catch (err) {
        throw new Error(`Failed to build multisig descriptors: ${errorText(err)}`);
      }
      group = create(MultisigGroupSchema, {
        ...group,
        descriptorReceive: descriptors.receiveDescriptor,
        descriptorChange: descriptors.changeDescriptor,
      });
      if (walletId) {
        await clients.lounge.syncGroup({ group: groupData(group), walletId });
      }
      if (!noBroadcast) {
        try {
          const published = await clients.lounge.publishGroup({ group: groupData(group), walletId });
          group = create(MultisigGroupSchema, { ...group, txid: published.txid });
        } catch (err) {
          throw new Error(`Failed to broadcast multisig group: ${errorText(err)}`);
        }
      }
      await clients.store.saveGroup({ group });
      onDone();
      onClose();
    } catch (err) {
      setError(`Failed to save multisig group: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  if (step.kind === 'key') {
    return (
      <Panel
        title="Add Public Key"
        onClose={onClose}
        onBack={goHome}
        busy={busy}
        footer={
          <>
            <FormError error={error} />
            <Button label="Save Key" onClick={canSaveKey && !busy ? saveKey : null} />
          </>
        }
      >
        <Fields>
          <Field label="Owner Name" value={owner} placeholder="Key owner name" onChange={setOwner} />
          <Field
            label="Extended Public Key (xPub)"
            value={xpub}
            placeholder="Paste xPub or generate wallet xPub"
            lines={4}
            onChange={(text) => {
              setXpub(text);
              setGenerated(false);
            }}
            trailing={<FieldButton icon="clipboardPaste" label="Paste" onClick={() => void paste()} />}
          />
          <Field label="Derivation Path" value={path} placeholder="m/84'/1'/0'/0/0" onChange={setPath} />
          <Field
            label="Master Fingerprint (Optional)"
            value={fingerprint}
            placeholder="e.g., d34db33f"
            onChange={setFingerprint}
          />
        </Fields>
        <div className="h-2" />
        <Row
          icon="key"
          title="Generate Wallet xPub"
          onClick={owner !== '' && path !== '' && walletId !== '' ? () => void generate(owner) : null}
        />
        <Row icon="folderOpen" title="Import Key" onClick={keyFile.open} />
        {keyFile.input}
      </Panel>
    );
  }

  if (step.kind === 'store') {
    return (
      <Panel title="Store on Chain" onClose={onClose} onBack={goHome}>
        <ChoiceRow
          icon="layers"
          title="On"
          subtitle="A transaction stores the group"
          selected={!noBroadcast}
          onClick={() => setNoBroadcast(false)}
        />
        <ChoiceRow icon="x" title="Off" subtitle="Not recommended" selected={noBroadcast} onClick={() => setNoBroadcast(true)} />
        <Note>
          With Off, you must manually back up the multisig configuration. This is very risky but in some situations has a
          privacy benefit
        </Note>
      </Panel>
    );
  }

  if (step.kind === 'details') {
    const { key } = step;
    return (
      <Panel title={key.owner} onClose={onClose} onBack={goHome}>
        <ValueRow label="Type" value={key.isWallet ? 'Wallet key' : 'External key'} />
        <ValueRow label="Path" value={key.path} />
        <ValueRow label="xPub" value={middleEllipsis(key.xpub, 8)} onClick={() => copyValue('xPub', key.xpub)} />
        {key.fingerprint !== '' && <ValueRow label="Fingerprint" value={key.fingerprint} />}
      </Panel>
    );
  }

  return (
    <Panel
      title="New Multisig Group"
      onClose={onClose}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <Button
            label="Save Multisig Group"
            loading={busy && canSave}
            onClick={canProceed && canSave && !busy ? () => void save() : null}
          />
        </>
      }
    >
      <Fields>
        <Field
          label="Multisig Group Name"
          value={name}
          placeholder="Enter a name for your multisig group"
          autoFocus
          onChange={(text) => {
            setName(text);
            setNameError(null);
          }}
        />
        <Labelled error={paramError}>
          <FieldPair>
            <Field label="Required Signatures" value={mText} placeholder="2" inputMode="numeric" onChange={(t) => setM(digits(t))} />
            <Field label="Total Keys" value={nText} placeholder="3" inputMode="numeric" onChange={(t) => setN(digits(t))} />
          </FieldPair>
        </Labelled>
      </Fields>
      <GroupTitle>Keys</GroupTitle>
      {keys.map((key, i) => (
        <div key={key.xpub} className="flex items-center gap-2">
          <div className="min-w-0 flex-1">
            <Row
              icon="shield"
              title={key.owner}
              subtitle={key.path}
              trailing={null}
              onClick={() => setStep({ kind: 'details', key })}
            />
          </div>
          <FieldButton icon="x" label="Remove" onClick={() => setKeys(keys.filter((_, j) => j !== i))} />
        </div>
      ))}
      <Row
        icon="plus"
        title="Add Public Key"
        subtitle={full && n > 0 ? 'Maximum keys reached' : `${keys.length} of ${n} keys`}
        onClick={full || !canProceed || busy ? null : () => void startKeys()}
      />
      <Row
        icon="layers"
        title="Store on Chain"
        trailing={<span className="shrink-0 text-[16px]">{noBroadcast ? 'Off' : 'On'}</span>}
        chevron
        onClick={() => setStep({ kind: 'store' })}
      />
    </Panel>
  );
}

type KeyInfo = { index: number; path: string; xpub: string; fingerprint: string; originPath: string };

/** The next key of this wallet for a group of another person. Save writes it to a file. */
export function GetKeyPanel({ onClose }: { onClose: () => void }) {
  const clients = useMultisigClients();
  const walletId = useWalletId();
  const network = useNetwork();
  const [info, setInfo] = useState<KeyInfo | null>(null);
  const [name, setName] = useState('');
  const [loadError, setLoadError] = useState<string | null>(null);
  const [saveError, setSaveError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const started = useRef(false);

  useEffect(() => {
    if (started.current || !walletId || !network.isSuccess) {
      return;
    }
    started.current = true;
    (async () => {
      const next = await clients.store.getNextAccountIndex({ additionalUsedIndices: [] });
      const path = `m/84'/${coinType(network.id)}/${next.nextIndex}'`;
      const derived = await clients.lounge.deriveWalletKey({ walletId, derivationPath: path });
      const index = next.nextIndex - 8000;
      setInfo({ index, path, xpub: derived.xpub, fingerprint: derived.fingerprint, originPath: derived.originPath });
      setName(`MyKey${index}`);
    })().catch((err: unknown) => setLoadError(`Failed to generate multisig key: ${errorText(err)}`));
  }, [clients, walletId, network.isSuccess, network.id]);

  const save = async () => {
    if (!info) {
      return;
    }
    const owner = name.trim();
    if (owner === '') {
      setSaveError('Please enter a key name');
      return;
    }
    setBusy(true);
    setSaveError(null);
    try {
      await clients.store.addSoloKey({
        key: { xpub: info.xpub, owner, derivationPath: info.path, fingerprint: info.fingerprint, originPath: info.originPath },
      });
      const file = `${owner}.conf`;
      downloadFile(file, keyFileJson({ owner, ...info }), 'application/json');
      toast(`Key saved to multisig.json and ${file}`, 'success');
      onClose();
    } catch (err) {
      setSaveError(`Failed to save key: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  const all: [string, string][] = info
    ? [
        ['Key Index', String(info.index)],
        ['Derivation Path', info.path],
        ['Extended Public Key', info.xpub],
        ['Key Fingerprint', info.fingerprint],
        ['Origin Path', info.originPath],
      ]
    : [];
  const lines = all.filter(([, value]) => value !== '');
  return (
    <Panel
      title="Get Multisig Key"
      onClose={onClose}
      busy={busy}
      footer={
        <>
          <FormError error={loadError ?? saveError} />
          <Button label="Save Key" loading={busy} onClick={info && !busy ? () => void save() : null} />
        </>
      }
    >
      {info ? (
        <>
          <Field
            label="Key Name"
            value={name}
            placeholder='Enter a name for this key (e.g., "Alice-Key1", "MyWalletKey")'
            onChange={(text) => {
              setName(text);
              setSaveError(null);
            }}
          />
          <div className="h-2" />
          {lines.map(([label, value]) => (
            <ValueRow key={label} label={label} value={middleEllipsis(value, 8)} title={value} onClick={() => copyValue(label, value)} />
          ))}
          <GroupTitle>Instructions</GroupTitle>
          <div className="text-[14px] leading-[1.35] whitespace-pre-line">{keyInstructions}</div>
        </>
      ) : (
        !loadError && <SkeletonRows label="Loading the key..." />
      )}
    </Panel>
  );
}

type Descriptor = { desc: string; active?: boolean; internal?: boolean; next?: number; range?: [number, number] };

/** A new receive address of the watch wallet of a group, and the group with that address recorded. */
async function fundingAddress(
  clients: MultisigClients,
  group: MultisigGroup,
  walletId: string,
): Promise<string> {
  const wallet = group.watchWalletName || `multisig_${group.id}`;
  await clients.lounge.syncGroup({ group: groupData(group), walletId });
  let updated = group;
  if (!group.descriptorReceive) {
    const built = await clients.lounge.buildDescriptors({ group: loungeGroup(group) });
    updated = create(MultisigGroupSchema, {
      ...group,
      descriptorReceive: built.receiveDescriptor,
      descriptorChange: built.changeDescriptor,
      watchWalletName: wallet,
    });
  }
  const want = updated.nextReceiveIndex;
  const listed = await coreCall<{ descriptors: Descriptor[] }>(clients, 'listdescriptors', [], wallet);
  const receive = listed.descriptors.find((d) => d.active && !d.internal);
  const coreNext = typeof receive?.next === 'number' ? receive.next : 0;
  if (receive && coreNext < want) {
    const rangeEnd = Math.max(want + 100, receive.range?.[1] ?? 0);
    const imported = await coreCall<{ success?: boolean }[]>(
      clients,
      'importdescriptors',
      [[{ desc: receive.desc, active: true, internal: false, range: [0, rangeEnd], next_index: want, timestamp: 'now' }]],
      wallet,
    );
    if (!imported[0]?.success) {
      throw new Error(`Could not move the watch wallet cursor to index ${want}`);
    }
  }
  const address = await coreCall<string>(clients, 'getnewaddress', [], wallet);
  if (typeof address !== 'string' || address === '') {
    throw new Error(`Failed to get a funding address from watch wallet ${wallet}`);
  }
  const index = Math.max(coreNext, want, 0);
  await clients.store.saveGroup(
    {
      group: create(MultisigGroupSchema, {
        ...updated,
        receiveAddresses: [...updated.receiveAddresses, create(AddressInfoSchema, { index, address, used: false })],
        nextReceiveIndex: index + 1,
      }),
    },
  );
  return address;
}

/** Gives an address that funds a group. Each visit takes one address of the group. */
export function FundGroupPanel({
  groups,
  group,
  onClose,
  onBack,
}: {
  groups: GroupView[];
  /** Null shows the groups first. */
  group: MultisigGroup | null;
  onClose: () => void;
  onBack?: () => void;
}) {
  const money = useMoney();
  const clients = useMultisigClients();
  const walletId = useWalletId();
  const [picked, setPicked] = useState<MultisigGroup | null>(null);
  const [address, setAddress] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const started = useRef(false);

  const fund = async (target: MultisigGroup) => {
    setPicked(target);
    setError(null);
    setBusy(true);
    try {
      if (!walletId) {
        throw new Error('No active wallet');
      }
      setAddress(await fundingAddress(clients, target, walletId));
    } catch (err) {
      setError(`Failed to generate address: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  useEffect(() => {
    if (group && walletId && !started.current) {
      started.current = true;
      void fund(group);
    }
  });

  if (picked && address) {
    return (
      <Panel
        title={`Fund ${picked.name}`}
        onClose={onClose}
        onBack={onBack}
        footer={<Button label="Copy" onClick={() => copyValue('Funding Address', address)} />}
      >
        <Note>Send Bitcoin to this address to fund the multisig group</Note>
        <Qr data={address} address={address} onCopy={() => copyValue('Funding Address', address)} />
      </Panel>
    );
  }
  const shown = group ? groups.filter((v) => v.group.id === group.id) : groups;
  return (
    <Panel
      title={group ? `Fund ${group.name}` : 'Select Multisig Group to Fund'}
      onClose={onClose}
      onBack={onBack}
      busy={busy}
      footer={error ? <FormError error={error} /> : undefined}
    >
      {shown.length === 0 && <Empty>No multisig groups available</Empty>}
      {shown.map((v) => (
        <Row
          key={v.group.id}
          icon="shield"
          title={v.group.name}
          subtitle={`${v.group.m} of ${v.group.n} · ${money.coin(v.balanceSats)}`}
          trailing={busy && v.group.id === picked?.id ? <Spinner size={16} /> : undefined}
          onClick={busy ? null : () => void fund(v.group)}
        />
      ))}
    </Panel>
  );
}

/** Spends from a funded group. The user selects the group when more than one has coins. */
export function MultisigSpendPanel({
  groups,
  transactions,
  onClose,
  onDone,
}: {
  groups: GroupView[];
  transactions: MultisigTransaction[];
  onClose: () => void;
  onDone: () => void;
}) {
  const money = useMoney();
  const funded = groups.filter((v) => v.balanceSats > 0n);
  const [picked, setPicked] = useState<GroupView | null>(funded.length === 1 ? funded[0] : null);
  if (picked) {
    return (
      <SpendPanel
        view={picked}
        transactions={transactions}
        onClose={onClose}
        onBack={funded.length === 1 ? undefined : () => setPicked(null)}
        onDone={() => {
          onDone();
          onClose();
        }}
      />
    );
  }
  return (
    <Panel title="Select Multisig Group" onClose={onClose}>
      {funded.length === 0 && <Empty>No funded multisig groups available.</Empty>}
      {funded.map((v) => (
        <Row
          key={v.group.id}
          icon="shield"
          title={v.group.name}
          subtitle={`${v.group.m} of ${v.group.n} · ${money.coin(v.balanceSats)} · ${v.utxos} UTXOs`}
          onClick={() => setPicked(v)}
        />
      ))}
    </Panel>
  );
}

/** Makes an unsigned transaction that spends from a group. */
export function SpendPanel({
  view,
  transactions,
  onClose,
  onBack,
  onDone,
}: {
  view: GroupView;
  transactions: MultisigTransaction[];
  onClose: () => void;
  onBack?: () => void;
  onDone: () => void;
}) {
  const clients = useMultisigClients();
  const walletId = useWalletId();
  const { ticker } = useNetwork();
  const money = useMoneyOf(ticker);
  const { group } = view;
  const coins = spendableCoins(
    view.coins,
    transactions.filter((t) => t.groupId === group.id),
  );
  const [destination, setDestination] = useState('');
  const [amountText, setAmountText] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const amount = parseCoin(amountText);
  const amountError =
    amountText.trim() === ''
      ? null
      : amount === null || amount <= 0n
        ? 'The amount must be more than zero.'
        : amount > coins.freeSats
          ? 'The amount is more than the available balance.'
          : null;
  const to = destination.trim();
  const ready = to !== '' && amountText.trim() !== '' && amountError === null;

  const submit = async () => {
    if (!ready || amount === null) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const subtractFee = amount >= coins.freeSats;
      if (!walletId) {
        throw new Error('No active wallet');
      }
      const stored = (await clients.store.listTransactions({ groupId: group.id })).transactions;
      const res = await clients.lounge.createSpendPsbt({
        group: groupData(group),
        walletId,
        destinations: [{ address: to, sats: amount }],
        subtractFeeFromOutputs: subtractFee,
        heldInputs: heldInputs(stored),
      });
      const psbt = res.psbtBase64;
      const tx = create(MultisigTransactionSchema, {
        id: transactionIdFor(psbt, to),
        groupId: group.id,
        initialPsbt: psbt,
        keyPsbts: group.keys.map((k) => ({ keyId: k.xpub, psbt, isSigned: false })),
        inputs: res.inputs.map((i) => ({ txid: i.txid, vout: i.vout })),
        destination: to,
        amount: btc(subtractFee ? amount - res.feeSats : amount),
        status: TxStatus.NEEDS_SIGNATURES,
        type: TxType.WITHDRAWAL,
        created: timestampFromDate(new Date()),
        fee: btc(res.feeSats),
        requiredSignatures: group.m,
      });
      await clients.store.saveTransaction({ transaction: tx });
      onDone();
    } catch (err) {
      setError(`Failed to create transaction: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Panel
      title="Create Transaction"
      onClose={onClose}
      onBack={onBack}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <Button label="Create Transaction" loading={busy} onClick={ready && !busy ? () => void submit() : null} />
        </>
      }
    >
      <BigValue value={money.coin(coins.freeSats)} detail={`Available in ${group.name}`} />
      <Fields>
        <Field
          label="Destination Address"
          value={destination}
          placeholder="Enter destination address"
          onChange={setDestination}
          trailing={
            <FieldButton
              icon="clipboardPaste"
              label="Paste"
              onClick={() => void pasteText().then(setDestination, (err: unknown) => setError(errorText(err)))}
            />
          }
        />
        <Field
          label={`Amount (${ticker.symbol})`}
          value={amountText}
          placeholder="0.00"
          inputMode="decimal"
          error={amountError}
          onChange={setAmountText}
          trailing={<Link label="Max" onClick={() => setAmountText(coinInputText(coins.freeSats))} />}
        />
      </Fields>
      <div className="h-2" />
      <ValueRow label="Spends From" value={`${group.m} of ${group.n} · ${coins.freeCount} UTXOs`} />
      {coins.heldSats > 0n && (
        <Note>{`Open drafts hold ${money.coin(coins.heldSats)}. Void a draft to spend it.`}</Note>
      )}
      <Note>{feeNote}</Note>
    </Panel>
  );
}

/** Imports the group that a transaction stores. */
export function ImportTxidPanel({ onClose, onDone }: { onClose: () => void; onDone: () => void }) {
  const clients = useMultisigClients();
  const misc = useBitwindowdClient(MiscService);
  const walletId = useWalletId();
  const [txid, setTxid] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [status, setStatus] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const findGroup = async (id: string): Promise<MultisigGroup> => {
    const lower = id.toLowerCase();
    const listed = await misc.listOPReturn({ search: id });
    const indexed = listed.opReturns.find((op) => op.txid === lower);
    if (!indexed) {
      const res = await clients.lounge.importGroupFromTxid({ txid: lower, walletId });
      if (!res.group) {
        throw new Error('Multisig group must have an ID');
      }
      return create(MultisigGroupSchema, { ...groupFromData(res.group, res.walletKeyIndices), txid: lower });
    }
    setStatus('Parsing transaction data...');
    const group = decodeIndexedGroup(indexed.message, id);
    setStatus('Validating wallet keys...');
    const owned = await clients.lounge.findWalletKeys({ group: groupData(group), walletId });
    return withWalletKeys(group, owned.walletKeyIndices);
  };

  const submit = async () => {
    setBusy(true);
    setError(null);
    setStatus(null);
    try {
      const id = txid.trim();
      if (!/^[0-9a-fA-F]{64}$/.test(id)) {
        setError('Invalid transaction ID format');
        return;
      }
      if (walletId === '') {
        setError('Cannot import multisig: no active wallet. Unlock or select a wallet, then try again.');
        return;
      }
      setStatus('Fetching transaction data...');
      const group = await findGroup(id);
      if (!group.keys.some((k) => k.isWallet)) {
        setError(
          `Cannot import multisig: this wallet cannot derive any of the ${group.keys.length} keys in the group. Import is only allowed if this wallet owns at least one key.`,
        );
        return;
      }
      setStatus('Setting up watch wallet...');
      await clients.lounge.syncGroup({ group: groupData(group), walletId });
      setStatus('Saving multisig group...');
      await clients.store.saveGroup({ group });
      toast(`Successfully imported multisig: ${group.name}`, 'success');
      onDone();
      onClose();
    } catch (err) {
      const text = errorText(err);
      setError(text.includes('Multisig group must have an ID') ? 'Invalid multisig data - missing group ID' : `Import failed: ${text}`);
    } finally {
      setStatus(null);
      setBusy(false);
    }
  };

  return (
    <Panel
      title="Import from TXID"
      onClose={onClose}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <Button label="Import" loading={busy} onClick={busy || txid.trim() === '' ? null : () => void submit()} />
        </>
      }
    >
      <Field
        label="Transaction ID (TXID)"
        value={txid}
        placeholder="Enter or paste transaction ID"
        lines={3}
        autoFocus
        detail={status}
        onChange={setTxid}
        trailing={
          <FieldButton
            icon="clipboardPaste"
            label="Paste"
            onClick={() => void pasteText().then(setTxid, () => setError('Failed to paste from clipboard'))}
          />
        }
      />
      <div className="h-2" />
      <Note>{importTxidNote}</Note>
    </Panel>
  );
}

/** True when the output pays the change descriptors of the group. */
async function isGroupChange(
  clients: MultisigClients,
  address: string,
  output: DecodedPsbt['outputs'][number],
  wallet: string,
  change: Set<string>,
): Promise<boolean> {
  const info = await coreCall<{ parent_desc?: string }>(clients, 'getaddressinfo', [address], wallet);
  if (info.parent_desc) {
    return change.has(info.parent_desc);
  }
  for (const descriptor of change) {
    for (const index of changeIndexes(output)) {
      const addresses = await coreCall<string[]>(clients, 'deriveaddresses', [descriptor, [index, index]]);
      if (addresses.includes(address)) {
        return true;
      }
    }
  }
  return false;
}

/** Imports a PSBT export file to one of the groups. */
export function ImportPsbtPanel({
  groups,
  onClose,
  onDone,
}: {
  groups: GroupView[];
  onClose: () => void;
  onDone: () => void;
}) {
  const clients = useMultisigClients();
  const [groupId, setGroupId] = useState<string | null>(null);
  const [file, setFile] = useState<{ name: string; data: PsbtImport } | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const load = (name: string, text: string) => {
    setError(null);
    try {
      setFile({ name, data: parsePsbtExport(text) });
    } catch (err) {
      setError(errorText(err));
    }
  };
  const picker = useFilePicker(
    (file) => void file.text().then((text) => load(file.name, text), (err) => setError(errorText(err))),
    'Choose File',
    '.json',
  );

  const submit = async () => {
    const group = groups.find((g) => g.group.id === groupId)?.group;
    if (!group || !file || file.data.transactionId === '' || file.data.psbt === '') {
      setError('Please select a file and choose a group');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const psbt = file.data.psbt.replace(/\s/g, '');
      const decoded = await coreCall<DecodedPsbt>(clients, 'decodepsbt', [psbt]);
      if (typeof decoded !== 'object' || decoded === null) {
        throw new Error('Invalid PSBT format');
      }
      const txId = file.data.transactionId.trim();
      const existing = await storedTransaction(clients, txId);
      if (existing && existing.groupId !== group.id) {
        throw new Error('PSBT targets a transaction in another group');
      }
      if (!existing) {
        await signedKeys(clients, psbt, group);
        const wallet = group.watchWalletName || `multisig_${group.id}`;
        await coreCall(clients, 'loadwallet', [wallet]).catch((err: unknown) => {
          if (!errorText(err).includes('already loaded')) {
            throw err;
          }
        });
        const listed = await coreCall<{ descriptors: Descriptor[] }>(clients, 'listdescriptors', [], wallet);
        const change = new Set(listed.descriptors.filter((d) => d.active && d.internal).map((d) => d.desc));
        let amount = 0n;
        const destinations: string[] = [];
        for (const [i, out] of decoded.tx.vout.entries()) {
          const address = out.scriptPubKey?.address;
          if (address && (await isGroupChange(clients, address, decoded.outputs[i], wallet, change))) {
            continue;
          }
          amount += BigInt(Math.round(out.value * 100_000_000));
          destinations.push(address ?? 'Unknown');
        }
        await clients.store.saveTransaction({
          transaction: create(MultisigTransactionSchema, {
            id: txId,
            groupId: group.id,
            initialPsbt: psbt,
            status: TxStatus.NEEDS_SIGNATURES,
            type: TxType.WITHDRAWAL,
            created: timestampFromDate(new Date()),
            amount: btc(amount),
            destination: destinations.length === 0 ? 'Unknown' : destinations.join(', '),
            fee: decoded.fee ?? 0,
            inputs: (decoded.tx.vin ?? []).map((v) => ({ txid: v.txid ?? '', vout: v.vout ?? 0 })),
            keyPsbts: group.keys.map((k) => ({ keyId: k.xpub, isSigned: false })),
            requiredSignatures: group.m,
          }),
        });
      }
      const signers = await recordPsbt(
        clients,
        txId,
        psbt,
        groups.map((g) => g.group),
      );
      toast(`PSBT imported successfully${signers.size === 0 ? ' (unsigned)' : ' (signed)'}`, 'success');
      onDone();
      onClose();
    } catch (err) {
      setError(`Failed to import PSBT: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Panel
      title="Import PSBT"
      onClose={onClose}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <Button label="Import" loading={busy} onClick={busy || !file ? null : () => void submit()} />
        </>
      }
    >
      <Select
        label="Select Multisig Group"
        placeholder={groups.length === 0 ? 'No multisig groups available' : 'Choose a multisig group'}
        options={groups.map((v) => ({ value: v.group.id, label: `${v.group.name} (${v.group.m} of ${v.group.n})` }))}
        selected={groupId}
        onChange={groups.length === 0 ? null : setGroupId}
      />
      <div className="h-2" />
      <Row
        icon="fileText"
        title={file?.name ?? 'Choose File'}
        subtitle={file ? 'Choose different file' : 'Select a JSON file containing the PSBT export'}
        onClick={picker.open}
      />
      {picker.input}
      {file && (
        <>
          <ValueRow label="Transaction" value={file.data.transactionId} />
          <ValueRow label="Status" value={file.data.isSigned ? 'Signed' : 'Unsigned'} />
          {file.data.keyOwner !== null && <ValueRow label="Key" value={file.data.keyOwner} />}
          {file.data.exportedAt !== null && <ValueRow label="Exported" value={file.data.exportedAt} />}
        </>
      )}
    </Panel>
  );
}
