'use client';

import { create } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { type ChangeEvent, type ReactNode, useEffect, useRef, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { CopyValue, monoClass } from '@/components/explorer-parts';
import { errorText } from '@/components/l1-overview';
import { Button, cx, DetailGroup, DetailLine, FieldLabel, InlineError, MaxButton, StackedDetail, StatusDot, TextInput } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { MiscService } from '@/gen/misc/v1/misc_pb';
import {
  AddressInfoSchema,
  type MultisigGroup,
  MultisigGroupSchema,
  type MultisigKey,
  MultisigKeySchema,
  type MultisigTransaction,
  MultisigTransactionSchema,
  TxStatus,
  TxType,
} from '@/gen/multisig/v1/multisig_pb';
import { downloadFile } from '@/lib/csv';
import { coinInputText, formatCoin, parseCoin } from '@/lib/format';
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
  keyStatus,
  loungeGroup,
  type PsbtImport,
  parameterError,
  parseKeyFile,
  parsePsbtExport,
  sats,
  shortHash,
  signatureCount,
  signatureProgress,
  spendableCoins,
  statusName,
  transactionIdFor,
  uniqueKeyName,
  walletKeys,
  withWalletKeys,
  xpubPrefix,
} from '@/lib/multisig';
import {
  type CallOptions,
  cleanupPsbt,
  coreCall,
  type GroupView,
  type MultisigClients,
  recordPsbt,
  signedKeys,
  storedTransaction,
  updateStatus,
  useMultisigClients,
} from '@/lib/multisig-queries';
import { useNetwork, useWallets } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';
import type { Ticker } from '@/lib/ticker';

type Coin = (sats: bigint) => string;

function useWalletId(): string {
  return useWallets().data?.activeWalletId ?? '';
}

async function readFile(e: ChangeEvent<HTMLInputElement>): Promise<{ name: string; text: string } | null> {
  const file = e.target.files?.[0];
  e.target.value = '';
  return file ? { name: file.name, text: await file.text() } : null;
}

/** A button that opens the browser file picker. */
export function FileButton({
  label,
  accept,
  variant = 'secondary',
  disabled,
  className,
  onFile,
}: {
  label: string;
  accept: string;
  variant?: 'primary' | 'secondary' | 'ghost';
  disabled?: boolean;
  className?: string;
  onFile: (file: { name: string; text: string }) => void;
}) {
  const input = useRef<HTMLInputElement>(null);
  return (
    <>
      <input
        ref={input}
        type="file"
        accept={accept}
        className="hidden"
        aria-label={label}
        onChange={(e) =>
          void readFile(e).then((file) => {
            if (file) {
              onFile(file);
            }
          })
        }
      />
      <Button variant={variant} disabled={disabled} className={className} onClick={() => input.current?.click()}>
        {label}
      </Button>
    </>
  );
}

function Box({ children, className }: { children: ReactNode; className?: string }) {
  return <div className={cx('flex flex-col gap-2 rounded-control bg-chip px-3 py-[13px] text-[13px]', className)}>{children}</div>;
}

const Muted = ({ children }: { children: ReactNode }) => <div className="text-[12px] break-words text-ink-2">{children}</div>;

/** A group row with its button, as the group pickers show it. */
function GroupRow({
  group,
  lines,
  button,
  busy,
  onPick,
}: {
  group: MultisigGroup;
  lines: string[];
  button: string;
  busy?: boolean;
  onPick: () => void;
}) {
  return (
    <div role="group" aria-label={group.name} className="flex items-center gap-4 rounded-control bg-chip px-3 py-[13px] text-[13px]">
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <div className="font-semibold break-words">{group.name}</div>
        <Muted>{`${group.m} of ${group.n} multisig`}</Muted>
        {lines.map((line) => (
          <Muted key={line}>{line}</Muted>
        ))}
      </div>
      <Button busy={busy} onClick={onPick}>
        {button}
      </Button>
    </div>
  );
}

async function pasteText(): Promise<string> {
  if (!navigator.clipboard?.readText) {
    throw new Error('the browser gives no clipboard access');
  }
  return (await navigator.clipboard.readText()).trim();
}

type DraftKey = {
  owner: string;
  xpub: string;
  path: string;
  fingerprint: string;
  originPath: string;
  isWallet: boolean;
};

export function CreateGroupDialog({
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
  const password = useWalletPassword('create-group-password');
  const [step, setStep] = useState(0);
  const [name, setName] = useState('');
  const [mText, setM] = useState('2');
  const [nText, setN] = useState('2');
  const [noBroadcast, setNoBroadcast] = useState(false);
  const [nameError, setNameError] = useState<string | null>(null);
  const [keys, setKeys] = useState<DraftKey[]>([]);
  const [owner, setOwner] = useState('');
  const [path, setPath] = useState("m/84'/1'/8000'");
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

  const next = async () => {
    if (!canProceed) {
      return;
    }
    if (groups.some((g) => g.name.toLowerCase() === name.trim().toLowerCase())) {
      setNameError('A multisig group with this name already exists');
      return;
    }
    setStep(1);
    used.clear();
    const first = uniqueKeyName(keys.map((k) => k.owner));
    setOwner(first);
    setPath("m/84'/1'/0'/0/0");
    await generate(first);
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
      setError(`Failed to paste from clipboard: ${err instanceof Error ? err.message : String(err)}`);
    }
  };

  const importKey = (file: { name: string; text: string }) => {
    try {
      const key = parseKeyFile(file.text);
      setOwner(key.owner);
      setXpub(key.xpub);
      setPath(key.path);
      setFingerprint(key.fingerprint);
      setImportedOrigin(key.originPath);
      setGenerated(false);
      setError(null);
    } catch (err) {
      setError(`Failed to import key: ${err instanceof Error ? err.message : String(err)}`);
    }
  };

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
    setError(null);
  };

  const save = async () => {
    if (keys.length !== n) {
      return;
    }
    const sorted = [...keys].sort((a, b) => (a.xpub < b.xpub ? -1 : a.xpub > b.xpub ? 1 : 0));
    const id = groupIdFor(sorted.map((k) => k.xpub));
    if (groups.some((g) => g.id === id)) {
      setError('A multisig group with these keys already exists');
      return;
    }
    const options = password.take();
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
        await clients.lounge.syncGroup({ group: groupData(group), walletId }, options);
      }
      if (!noBroadcast) {
        try {
          const published = await clients.lounge.publishGroup({ group: groupData(group), walletId }, options);
          group = create(MultisigGroupSchema, { ...group, txid: published.txid });
        } catch (err) {
          throw new Error(`Failed to broadcast multisig group: ${errorText(err)}`);
        }
      }
      await clients.store.saveGroup({ group }, options);
      onDone();
      onClose();
    } catch (err) {
      setError(`Failed to save multisig group: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Dialog
      title={step === 0 ? 'Create Multisig Group' : 'Import Public Keys'}
      subtitle={step === 0 ? 'Set up your multisig parameters' : `Add public keys to your multisig group (${keys.length}/${n})`}
      onClose={onClose}
      onSubmit={() => void (step === 0 ? next() : save())}
      className="w-[600px]"
    >
      <InlineError>{error}</InlineError>
      {step === 0 ? (
        <>
          <div>
            <FieldLabel htmlFor="ms-name">Multisig Group Name</FieldLabel>
            <TextInput
              id="ms-name"
              autoFocus
              value={name}
              placeholder="Enter a name for your multisig group"
              onChange={(e) => {
                setName(e.target.value);
                setNameError(null);
              }}
            />
          </div>
          <div className="grid grid-cols-2 gap-2">
            <div>
              <FieldLabel htmlFor="ms-m">Required Signatures (m)</FieldLabel>
              <TextInput id="ms-m" inputMode="numeric" value={mText} placeholder="2" onChange={(e) => setM(e.target.value)} />
            </div>
            <div>
              <FieldLabel htmlFor="ms-n">Total Keys (n)</FieldLabel>
              <TextInput id="ms-n" inputMode="numeric" value={nText} placeholder="3" onChange={(e) => setN(e.target.value)} />
            </div>
          </div>
          {paramError && <div className="text-[12px] text-negative">{paramError}</div>}
          <label className="flex cursor-pointer items-center gap-2 text-[13px]">
            <input type="checkbox" checked={noBroadcast} onChange={(e) => setNoBroadcast(e.target.checked)} />
            Do not store on chain (Not recommended)
          </label>
          {noBroadcast && (
            <div className="rounded-control bg-accent/10 px-3 py-[10px] text-[12px] text-accent">
              If you check this box, you must manually back up the multisig configuration. This is very risky but in some
              situations has a privacy benefit
            </div>
          )}
        </>
      ) : (
        <>
          <Box>
            <div className="flex flex-wrap items-baseline gap-x-4">
              <span className="font-semibold break-all">{name}</span>
              <Muted>{`${m}-of-${n} multisig`}</Muted>
            </div>
            <Muted>{`Keys added: ${keys.length}/${n}`}</Muted>
            {full && <div className="text-[12px] text-accent">Maximum keys reached</div>}
          </Box>
          {keys.length !== n && (
            <Box className="gap-3">
              <div className="font-semibold">Add Public Key</div>
              <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                <div>
                  <FieldLabel htmlFor="ms-owner">Owner Name</FieldLabel>
                  <TextInput id="ms-owner" value={owner} placeholder="Key owner name" onChange={(e) => setOwner(e.target.value)} />
                </div>
                <div>
                  <FieldLabel htmlFor="ms-path">Derivation Path</FieldLabel>
                  <TextInput id="ms-path" value={path} placeholder="m/84'/1'/0'/0/0" onChange={(e) => setPath(e.target.value)} />
                </div>
              </div>
              <div>
                <FieldLabel htmlFor="ms-xpub">Extended Public Key (xPub)</FieldLabel>
                <TextInput
                  id="ms-xpub"
                  value={xpub}
                  placeholder="Paste xPub or generate wallet xPub"
                  onChange={(e) => {
                    setXpub(e.target.value);
                    setGenerated(false);
                  }}
                  trailing={
                    <button type="button" className="text-[12px] font-semibold hover:text-accent" disabled={full} onClick={() => void paste()}>
                      Paste
                    </button>
                  }
                />
              </div>
              <div>
                <FieldLabel htmlFor="ms-fp">Master Fingerprint (Optional)</FieldLabel>
                <TextInput id="ms-fp" value={fingerprint} placeholder="e.g., d34db33f" onChange={(e) => setFingerprint(e.target.value)} />
              </div>
              <div className="flex flex-wrap gap-2">
                <Button
                  variant="secondary"
                  disabled={owner === '' || path === '' || walletId === '' || full}
                  busy={busy}
                  onClick={() => void generate(owner)}
                >
                  Generate Wallet xPub
                </Button>
                <FileButton label="Import Key" accept=".json,.conf" disabled={full} onFile={importKey} />
              </div>
              <Button disabled={!canSaveKey} onClick={saveKey}>
                Save Key
              </Button>
            </Box>
          )}
          {keys.length > 0 && (
            <>
              <div className="flex items-center justify-between gap-2">
                <div className="font-semibold">{`Saved Keys (${keys.length})`}</div>
                <span
                  className={cx(
                    'rounded-control px-2 py-1 text-[12px]',
                    keys.length === n ? 'bg-info/10 text-info' : 'bg-accent/10 text-accent',
                  )}
                >
                  {keys.length === n ? 'Ready to save' : `Need ${n - keys.length} more`}
                </span>
              </div>
              {keys.map((key, i) => (
                <Box key={key.xpub}>
                  <div className="flex items-center gap-2">
                    <div className="flex min-w-0 flex-1 flex-col gap-1">
                      <div className="font-semibold break-all">{`${i + 1}. ${key.owner}`}</div>
                      <span
                        className={cx(
                          'self-start rounded-control px-1.5 py-0.5 text-[12px]',
                          key.isWallet ? 'bg-info/10 text-info' : 'bg-accent/10 text-accent',
                        )}
                      >
                        {key.isWallet ? 'Wallet Key' : 'External Key'}
                      </span>
                    </div>
                    <Button variant="ghost" onClick={() => setKeys(keys.filter((_, j) => j !== i))}>
                      Remove
                    </Button>
                  </div>
                  <Muted>{`Path: ${key.path}`}</Muted>
                  <Muted>{`xPub: ${key.xpub.slice(0, 20)}...`}</Muted>
                </Box>
              ))}
            </>
          )}
          {keys.length === n && password.field}
        </>
      )}
      <div className="flex items-center justify-between gap-2">
        {step > 0 ? (
          <Button variant="ghost" onClick={() => setStep(0)}>
            Back
          </Button>
        ) : (
          <span />
        )}
        {step === 0 ? (
          <Button type="submit" disabled={!canProceed} busy={busy}>
            Next
          </Button>
        ) : keys.length === n ? (
          <Button type="submit" busy={busy}>
            Save Multisig Group
          </Button>
        ) : (
          <Button disabled>{`Need ${n - keys.length} more key(s)`}</Button>
        )}
      </div>
    </Dialog>
  );
}

export function ImportTxidDialog({ onClose, onDone }: { onClose: () => void; onDone: (name: string) => void }) {
  const clients = useMultisigClients();
  const misc = useBitwindowdClient(MiscService);
  const walletId = useWalletId();
  const password = useWalletPassword('import-txid-password');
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
    const options = password.take();
    setBusy(true);
    setError(null);
    setStatus(null);
    try {
      const id = txid.trim();
      if (id === '') {
        setError('Please enter a transaction ID');
        return;
      }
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
      await clients.lounge.syncGroup({ group: groupData(group), walletId }, options);
      setStatus('Saving multisig group...');
      await clients.store.saveGroup({ group }, options);
      onDone(group.name);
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
    <Dialog
      title="Import Multisig from TXID"
      subtitle="Import multisig group data from transaction OP_RETURN"
      onClose={onClose}
      onSubmit={() => void submit()}
    >
      <InlineError>{error}</InlineError>
      <div className="text-[13px]">Enter the transaction ID containing the multisig data:</div>
      <div>
        <FieldLabel htmlFor="import-txid">Transaction ID (TXID)</FieldLabel>
        <TextInput
          id="import-txid"
          autoFocus
          disabled={busy}
          value={txid}
          placeholder="Enter or paste transaction ID"
          onChange={(e) => setTxid(e.target.value)}
          trailing={
            <button
              type="button"
              disabled={busy}
              className="text-[12px] font-semibold hover:text-accent"
              onClick={() =>
                void pasteText().then(setTxid, () => setError('Failed to paste from clipboard'))
              }
            >
              Paste
            </button>
          }
        />
      </div>
      <div className="flex flex-col gap-2 rounded-control border border-info/30 bg-info/10 px-3 py-3 text-info">
        <div className="text-[13px] font-semibold">Note:</div>
        <div className="text-[12px]">
          This will scan the transaction for OP_RETURN data containing multisig configuration. If the data was encrypted, it
          cannot be imported this way. Only unencrypted (base64 encoded) multisig data can be imported.
        </div>
      </div>
      {status && (
        <div role="status" className="rounded-control border border-accent/30 bg-accent/10 px-3 py-3 text-[13px] text-accent">
          {status}
        </div>
      )}
      {password.field}
      <Button type="submit" busy={busy} disabled={txid.trim() === ''} className="self-start">
        Import
      </Button>
    </Dialog>
  );
}

type KeyInfo = { index: number; path: string; xpub: string; fingerprint: string; originPath: string };

export function GetKeyDialog({ onClose, onDone }: { onClose: () => void; onDone: (text: string) => void }) {
  const clients = useMultisigClients();
  const walletId = useWalletId();
  const network = useNetwork();
  const password = useWalletPassword('get-key-password');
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
    const options = password.take();
    setBusy(true);
    setSaveError(null);
    try {
      await clients.store.addSoloKey(
        { key: { xpub: info.xpub, owner, derivationPath: info.path, fingerprint: info.fingerprint, originPath: info.originPath } },
        options,
      );
      const file = `${owner}.conf`;
      downloadFile(file, keyFileJson({ owner, ...info }), 'application/json');
      onDone(`Key saved to multisig.json and ${file}`);
      onClose();
    } catch (err) {
      setSaveError(`Failed to save key: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  const readOnly = (id: string, label: string, value: string) => (
    <div>
      <FieldLabel htmlFor={id}>{label}</FieldLabel>
      <TextInput id={id} readOnly value={value} className={monoClass} />
    </div>
  );

  return (
    <Dialog
      title="Get Multisig Key"
      subtitle="Your next available key for multisig wallet creation"
      onClose={onClose}
      onSubmit={() => void save()}
    >
      <InlineError>{loadError}</InlineError>
      {info && (
        <>
          <div className="text-[15px] font-semibold">Your Multisig Key Information:</div>
          {readOnly('key-index', 'Key Index', String(info.index))}
          {readOnly('key-path', 'Derivation Path', info.path)}
          {readOnly('key-xpub', 'Extended Public Key (xpub)', info.xpub)}
          {readOnly('key-fp', 'Key Fingerprint', info.fingerprint)}
          {readOnly('key-origin', 'Origin Path', info.originPath)}
          <div>
            <FieldLabel htmlFor="key-name">Key Name</FieldLabel>
            <TextInput
              id="key-name"
              value={name}
              placeholder='Enter a name for this key (e.g., "Alice-Key1", "MyWalletKey")'
              onChange={(e) => {
                setName(e.target.value);
                setSaveError(null);
              }}
            />
          </div>
          <div className="flex flex-col gap-2 rounded-control border border-info/30 bg-info/10 px-3 py-3 text-info">
            <div className="text-[13px] font-semibold">Instructions:</div>
            <div className="text-[12px] whitespace-pre-line">
              {
                '1. Give your key a meaningful name above\n2. Share this information with other multisig participants\n3. Use the derivation path when creating the multisig wallet\n4. Each participant needs their own unique key and path\n5. Keep your private keys secure - never share them!'
              }
            </div>
          </div>
          {password.field}
          <Button type="submit" busy={busy} className="self-start">
            Save Key
          </Button>
        </>
      )}
      <InlineError>{saveError}</InlineError>
    </Dialog>
  );
}

type Descriptor = { desc: string; active?: boolean; internal?: boolean; next?: number; range?: [number, number] };

/** A new receive address of the watch wallet of a group, and the group with that address recorded. */
async function fundingAddress(
  clients: MultisigClients,
  group: MultisigGroup,
  walletId: string,
  options: CallOptions,
): Promise<string> {
  const wallet = group.watchWalletName || `multisig_${group.id}`;
  await clients.lounge.syncGroup({ group: groupData(group), walletId }, options);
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
  const listed = await coreCall<{ descriptors: Descriptor[] }>(clients, 'listdescriptors', [], options, wallet);
  const receive = listed.descriptors.find((d) => d.active && !d.internal);
  const coreNext = typeof receive?.next === 'number' ? receive.next : 0;
  if (receive && coreNext < want) {
    const rangeEnd = Math.max(want + 100, receive.range?.[1] ?? 0);
    const imported = await coreCall<{ success?: boolean }[]>(
      clients,
      'importdescriptors',
      [[{ desc: receive.desc, active: true, internal: false, range: [0, rangeEnd], next_index: want, timestamp: 'now' }]],
      options,
      wallet,
    );
    if (!imported[0]?.success) {
      throw new Error(`Could not move the watch wallet cursor to index ${want}`);
    }
  }
  const address = await coreCall<string>(clients, 'getnewaddress', [], options, wallet);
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
    options,
  );
  return address;
}

export function FundGroupDialog({ groups, coin, onClose }: { groups: GroupView[]; coin: Coin; onClose: () => void }) {
  const clients = useMultisigClients();
  const walletId = useWalletId();
  const password = useWalletPassword('fund-password');
  const [picked, setPicked] = useState<MultisigGroup | null>(null);
  const [address, setAddress] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const fund = async (group: MultisigGroup) => {
    const options = password.take();
    setPicked(group);
    setError(null);
    setBusy(true);
    try {
      if (!walletId) {
        throw new Error('No active wallet');
      }
      setAddress(await fundingAddress(clients, group, walletId, options));
    } catch (err) {
      setError(`Failed to generate address: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  if (picked && address) {
    return (
      <Dialog
        title={`Fund ${picked.name}`}
        subtitle="Send Bitcoin to this address to fund the multisig group"
        onClose={onClose}
        onSubmit={onClose}
      >
        <div>
          <FieldLabel>Funding Address</FieldLabel>
          <div className="flex min-h-10 items-center gap-2 rounded-control bg-sunken px-4 py-2">
            <span className={cx('min-w-0 flex-1 text-[14px] break-all', monoClass)}>{address}</span>
            <CopyValue text="Copy" value={address} />
          </div>
        </div>
      </Dialog>
    );
  }

  return (
    <Dialog
      title="Select Multisig Group to Fund"
      subtitle="Choose which group you want to generate a funding address for"
      onClose={onClose}
      onSubmit={() => {}}
    >
      <InlineError>{error}</InlineError>
      {password.field}
      {groups.length === 0 ? (
        <Muted>No multisig groups available</Muted>
      ) : (
        groups.map((v) => (
          <GroupRow
            key={v.group.id}
            group={v.group}
            lines={[`Balance: ${coin(v.balanceSats)}`]}
            button="Fund This Group"
            busy={busy}
            onPick={() => void fund(v.group)}
          />
        ))
      )}
    </Dialog>
  );
}

export function CreateTransactionDialog({
  groups,
  single,
  transactions,
  ticker,
  onClose,
  onDone,
}: {
  groups: GroupView[];
  single: boolean;
  transactions: MultisigTransaction[];
  ticker: Ticker;
  onClose: () => void;
  onDone: () => void;
}) {
  const [picked, setPicked] = useState<GroupView | null>(single ? (groups[0] ?? null) : null);
  if (!picked) {
    return (
      <Dialog title="Select Multisig Group" subtitle="Choose a funded group to create a transaction" onClose={onClose} onSubmit={() => {}}>
        {groups.length === 0 ? (
          <>
            <div className="text-[13px] text-ink-2">No funded multisig groups available.</div>
            <Muted>Fund a group first to create transactions.</Muted>
          </>
        ) : (
          <>
            <div className="text-[13px] font-semibold">{`Funded Groups (${groups.length})`}</div>
            {groups.map((v) => (
              <GroupRow
                key={v.group.id}
                group={v.group}
                lines={[`Balance: ${formatCoin(v.balanceSats, ticker.symbol)}`, `UTXOs: ${v.utxos}`]}
                button="Select Group"
                onPick={() => setPicked(v)}
              />
            ))}
          </>
        )}
      </Dialog>
    );
  }
  return (
    <SpendForm
      view={picked}
      transactions={transactions.filter((t) => t.groupId === picked.group.id)}
      ticker={ticker}
      onClose={onClose}
      onDone={onDone}
    />
  );
}

function SpendForm({
  view,
  transactions,
  ticker,
  onClose,
  onDone,
}: {
  view: GroupView;
  transactions: MultisigTransaction[];
  ticker: Ticker;
  onClose: () => void;
  onDone: () => void;
}) {
  const clients = useMultisigClients();
  const walletId = useWalletId();
  const password = useWalletPassword('spend-password');
  const { group } = view;
  const coins = spendableCoins(view.coins, transactions);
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
    const options = password.take();
    setBusy(true);
    setError(null);
    try {
      const subtractFee = amount >= coins.freeSats;
      if (!walletId) {
        throw new Error('No active wallet');
      }
      const stored = (await clients.store.listTransactions({ groupId: group.id })).transactions;
      const res = await clients.lounge.createSpendPsbt(
        {
          group: groupData(group),
          walletId,
          destinations: [{ address: to, sats: amount }],
          subtractFeeFromOutputs: subtractFee,
          heldInputs: heldInputs(stored),
        },
        options,
      );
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
      await clients.store.saveTransaction({ transaction: tx }, options);
      onDone();
      onClose();
    } catch (err) {
      setError(`Failed to create transaction: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Dialog
      title="Create Transaction"
      subtitle={`Spend from ${group.name} (${group.m} of ${group.n})`}
      onClose={onClose}
      onSubmit={() => void submit()}
    >
      <InlineError>{error}</InlineError>
      <div className="text-[13px]">
        {`Available Balance: ${formatCoin(coins.freeSats, ticker.symbol)} (${coins.freeCount} UTXOs)`}
      </div>
      {coins.heldSats > 0n && (
        <Muted>{`Open drafts hold ${formatCoin(coins.heldSats, ticker.symbol)}. Void a draft to spend it.`}</Muted>
      )}
      <div>
        <FieldLabel htmlFor="spend-to">Destination Address</FieldLabel>
        <TextInput
          id="spend-to"
          autoFocus
          value={destination}
          placeholder="Enter destination address"
          onChange={(e) => setDestination(e.target.value)}
        />
      </div>
      <div>
        <FieldLabel htmlFor="spend-amount">{`Amount (${ticker.symbol})`}</FieldLabel>
        <TextInput
          id="spend-amount"
          inputMode="decimal"
          value={amountText}
          onChange={(e) => setAmountText(e.target.value)}
          trailing={<MaxButton onClick={() => setAmountText(coinInputText(coins.freeSats))} />}
        />
        {amountError && <div className="mt-1 text-[12px] text-negative">{amountError}</div>}
      </div>
      <Muted>The fee comes from change. If you spend the full balance, it comes from the payment.</Muted>
      {password.field}
      <Button type="submit" busy={busy} disabled={!ready}>
        Create Transaction
      </Button>
    </Dialog>
  );
}

/** True when the output pays the change descriptors of the group. */
async function isGroupChange(
  clients: MultisigClients,
  address: string,
  output: DecodedPsbt['outputs'][number],
  wallet: string,
  change: Set<string>,
  options: CallOptions,
): Promise<boolean> {
  const info = await coreCall<{ parent_desc?: string }>(clients, 'getaddressinfo', [address], options, wallet);
  if (info.parent_desc) {
    return change.has(info.parent_desc);
  }
  for (const descriptor of change) {
    for (const index of changeIndexes(output)) {
      const addresses = await coreCall<string[]>(clients, 'deriveaddresses', [descriptor, [index, index]], options);
      if (addresses.includes(address)) {
        return true;
      }
    }
  }
  return false;
}

export function ImportPsbtDialog({
  groups,
  coin,
  onClose,
  onDone,
}: {
  groups: GroupView[];
  coin: Coin;
  onClose: () => void;
  onDone: (text: string) => void;
}) {
  const clients = useMultisigClients();
  const password = useWalletPassword('import-psbt-password');
  const [picked, setPicked] = useState<MultisigGroup | null>(null);
  const [file, setFile] = useState<{ name: string; data: PsbtImport } | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const load = (picked: { name: string; text: string }) => {
    setError(null);
    try {
      setFile({ name: picked.name, data: parsePsbtExport(picked.text) });
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    }
  };

  const submit = async () => {
    if (!picked || !file || file.data.transactionId === '' || file.data.psbt === '') {
      setError('Please select a file and choose a group');
      return;
    }
    const options = password.take();
    setBusy(true);
    setError(null);
    try {
      const psbt = file.data.psbt.replace(/\s/g, '');
      const decoded = await coreCall<DecodedPsbt>(clients, 'decodepsbt', [psbt], options);
      if (typeof decoded !== 'object' || decoded === null) {
        throw new Error('Invalid PSBT format');
      }
      const group = groups.find((g) => g.group.id === picked.id)?.group;
      if (!group) {
        throw new Error('Group not found');
      }
      const txId = file.data.transactionId.trim();
      const existing = await storedTransaction(clients, txId);
      if (existing && existing.groupId !== group.id) {
        throw new Error('PSBT targets a transaction in another group');
      }
      if (!existing) {
        await signedKeys(clients, psbt, group);
        const wallet = group.watchWalletName || `multisig_${group.id}`;
        await coreCall(clients, 'loadwallet', [wallet], options).catch((err: unknown) => {
          if (!errorText(err).includes('already loaded')) {
            throw err;
          }
        });
        const listed = await coreCall<{ descriptors: Descriptor[] }>(clients, 'listdescriptors', [], options, wallet);
        const change = new Set(listed.descriptors.filter((d) => d.active && d.internal).map((d) => d.desc));
        let amount = 0n;
        const destinations: string[] = [];
        for (const [i, out] of decoded.tx.vout.entries()) {
          const address = out.scriptPubKey?.address;
          if (address && (await isGroupChange(clients, address, decoded.outputs[i], wallet, change, options))) {
            continue;
          }
          amount += BigInt(Math.round(out.value * 100_000_000));
          destinations.push(address ?? 'Unknown');
        }
        await clients.store.saveTransaction(
          {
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
          },
          options,
        );
      }
      const signers = await recordPsbt(
        clients,
        txId,
        psbt,
        groups.map((g) => g.group),
        options,
      );
      onDone(`PSBT imported successfully${signers.size === 0 ? ' (unsigned)' : ' (signed)'}`);
      onClose();
    } catch (err) {
      setError(`Failed to import PSBT: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  if (!picked) {
    return (
      <Dialog title="Select Multisig Group" subtitle="Choose which group this PSBT belongs to" onClose={onClose} onSubmit={() => {}}>
        <InlineError>{error}</InlineError>
        {groups.length === 0 ? (
          <Muted>No multisig groups available</Muted>
        ) : (
          groups.map((v) => (
            <GroupRow
              key={v.group.id}
              group={v.group}
              lines={[`Balance: ${coin(v.balanceSats)}`]}
              button="Select Group"
              onPick={() => setPicked(v.group)}
            />
          ))
        )}
      </Dialog>
    );
  }

  return (
    <Dialog
      title="Import PSBT"
      subtitle={`Import a partially signed Bitcoin transaction for ${picked.name}`}
      onClose={onClose}
      onSubmit={() => void submit()}
    >
      <InlineError>{error}</InlineError>
      <div className="flex items-center gap-2 rounded-control border border-info/30 bg-info/10 px-3 py-3">
        <div className="flex min-w-0 flex-1 flex-col gap-1">
          <div className="text-[13px] font-semibold break-words">{`Selected Group: ${picked.name}`}</div>
          <Muted>{`${picked.m} of ${picked.n} multisig`}</Muted>
        </div>
        <Button variant="ghost" onClick={() => setPicked(null)}>
          Change
        </Button>
      </div>
      <div className={cx('flex flex-col gap-3 rounded-control border px-4 py-4', file ? 'border-positive/50 bg-positive/5' : 'border-line')}>
        <div className="flex flex-col gap-1 text-[13px]">
          <div className="font-semibold break-all">{file?.name ?? 'No file selected'}</div>
          {file ? (
            <>
              <Muted>{`Transaction: ${file.data.transactionId}`}</Muted>
              <Muted>{`Status: ${file.data.isSigned ? 'Signed' : 'Unsigned'}`}</Muted>
              {file.data.keyOwner !== null && <Muted>{`Key: ${file.data.keyOwner}`}</Muted>}
            </>
          ) : (
            <Muted>Select a JSON file containing the PSBT export</Muted>
          )}
        </div>
        <FileButton
          label={file ? 'Choose Different File' : 'Choose File'}
          accept=".json"
          variant={file ? 'secondary' : 'primary'}
          disabled={busy}
          onFile={load}
        />
      </div>
      {file && (
        <Box>
          <div className="text-[12px] font-semibold">Import Details:</div>
          {file.data.exportedAt !== null && <Muted>{`Exported: ${file.data.exportedAt}`}</Muted>}
        </Box>
      )}
      {password.field}
      <Button type="submit" busy={busy} disabled={!file} className="self-end">
        Import
      </Button>
    </Dialog>
  );
}

export function SignDialog({
  tx,
  group,
  groups,
  coin,
  onClose,
  onDone,
}: {
  tx: MultisigTransaction;
  group: MultisigGroup;
  groups: MultisigGroup[];
  coin: Coin;
  onClose: () => void;
  onDone: (text: string) => void;
}) {
  const clients = useMultisigClients();
  const walletId = useWalletId();
  const password = useWalletPassword('sign-password', true);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const unsigned = walletKeys(group).filter((k) => !tx.keyPsbts.some((kp) => kp.keyId === k.xpub && kp.isSigned));

  const sign = async () => {
    const options = password.take();
    setBusy(true);
    setError(null);
    try {
      const before = signatureCount(tx);
      if (walletKeys(group).length === 0) {
        throw new Error('No wallet keys found in group');
      }
      if (!tx.keyPsbts.some((kp) => !kp.isSigned && kp.psbt !== '' && walletKeys(group).some((k) => k.xpub === kp.keyId))) {
        setError('No unsigned PSBTs available to sign');
        return;
      }
      if (!walletId) {
        throw new Error('No active wallet');
      }
      const res = await clients.lounge
        .signTransaction({ psbtBase64: tx.initialPsbt, group: groupData(group), walletId }, options)
        .catch((err: unknown) => {
          throw new Error(`Multisig PSBT signing failed: ${errorText(err)}`);
        });
      await recordPsbt(clients, tx.id, res.psbtBase64, groups, options);
      const after = await storedTransaction(clients, tx.id);
      const count = after ? signatureCount(after) : 0;
      if (count <= before) {
        onDone('Failed to add signatures to transaction');
      } else {
        onDone(
          res.isComplete
            ? 'Transaction signed and completed successfully!'
            : `Transaction signed successfully (${count}/${group.m} signatures)`,
        );
      }
      onClose();
    } catch (err) {
      setError(`Failed to sign transaction: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Dialog
      title="Sign Transaction Preview"
      subtitle="Review transaction details before signing"
      onClose={onClose}
      onSubmit={() => void sign()}
      closable={!busy}
    >
      <DetailGroup title="Transaction Details">
        <DetailLine label="Transaction ID" value={shortHash(tx.id)} />
        <DetailLine label="Group" value={group.name} />
        <DetailLine label="Amount" value={coin(sats(tx.amount))} />
        <DetailLine label="Fee" value={coin(sats(tx.fee))} />
        <StackedDetail label="Destination" value={tx.destination} />
      </DetailGroup>
      <DetailGroup title="Signing Information">
        <DetailLine label="Current Signatures" value={`${signatureCount(tx)}/${group.m}`} />
        <DetailLine label="Wallet Keys Available" value={unsigned.length} />
        {unsigned.length > 0 && <DetailLine label="Keys to be signed" value={unsigned.map((k) => k.owner).join(', ')} />}
      </DetailGroup>
      <DetailGroup title="Key Status">
        {group.keys.map((key: MultisigKey) => {
          const status = keyStatus(tx, key);
          return (
            <div key={key.xpub} className="flex items-center gap-2 text-[13px]">
              <div className="flex min-w-0 flex-1 flex-col">
                <span className="font-semibold break-words">{key.owner}</span>
                {key.isWallet && <span className="text-[12px] text-ink-2">Wallet Key</span>}
              </div>
              <StatusDot tone={status.tone} />
              <span>{status.label}</span>
            </div>
          );
        })}
      </DetailGroup>
      <div className="flex flex-col gap-2">
        {password.field}
        <InlineError>{error}</InlineError>
      </div>
      <Button type="submit" busy={busy} disabled={unsigned.length === 0} className="w-full">
        Sign Transaction
      </Button>
    </Dialog>
  );
}

export function CombineBroadcastDialog({
  transactions,
  groups,
  coin,
  onReload,
  onClose,
  onDone,
}: {
  transactions: MultisigTransaction[];
  groups: MultisigGroup[];
  coin: Coin;
  onReload: () => void;
  onClose: () => void;
  onDone: (txid: string) => void;
}) {
  const clients = useMultisigClients();
  const password = useWalletPassword('combine-password');
  const eligible = transactions.filter(
    (t) => t.status === TxStatus.READY_TO_COMBINE || t.status === TxStatus.READY_FOR_BROADCAST,
  );
  const [selectedId, setSelectedId] = useState<string | null>(eligible[0]?.id ?? null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const selected = eligible.find((t) => t.id === selectedId) ?? eligible[0];
  const groupOf = (tx: MultisigTransaction) => groups.find((g) => g.id === tx.groupId);

  const run = async () => {
    if (!selected) {
      return;
    }
    const options = password.take();
    setBusy(true);
    setError(null);
    try {
      const group = groupOf(selected);
      if (!group) {
        throw new Error('Group not found');
      }
      const signed = [...new Set(selected.keyPsbts.filter((k) => k.isSigned && k.psbt !== '').map((k) => k.psbt))];
      if (signed.length === 0) {
        throw new Error('No signed PSBTs found');
      }
      if (signatureCount(selected) < group.m) {
        throw new Error(`Insufficient signatures: ${signatureCount(selected)}/${group.m} required`);
      }
      const res = await clients.lounge.combineAndBroadcast({ psbts: signed, group: groupData(group) }, options);
      await updateStatus(clients, selected.id, TxStatus.BROADCASTED, options, { txid: res.txid, broadcastTime: new Date() });
      await cleanupPsbt(clients, selected.id, groups, options);
      onDone(res.txid);
      onClose();
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  const details = (tx: MultisigTransaction) => {
    const group = groupOf(tx);
    return (
      <div className="flex flex-col gap-2 rounded-control border border-info/20 bg-info/5 px-3 py-3 text-[12px]">
        <div className="font-semibold">Transaction Details:</div>
        <Muted>{`ID: ${tx.id}`}</Muted>
        <Muted>{`Group: ${group?.name} (${group?.m} of ${group?.n})`}</Muted>
        <Muted>{`Amount: ${coin(sats(tx.amount))}`}</Muted>
        <Muted>{`Destination: ${tx.destination}`}</Muted>
        <Muted>{`Signatures: ${signatureProgress(tx, group?.m ?? 0)} required`}</Muted>
        <Muted>{`Status: ${statusName[tx.status]}`}</Muted>
      </div>
    );
  };

  return (
    <Dialog
      title="Combine & Broadcast"
      subtitle={eligible.length === 0 ? 'No transactions ready for processing' : 'Select transaction to combine PSBTs and broadcast'}
      headerEnd={
        <Button variant="ghost" className="h-7 px-2" onClick={onReload}>
          Refresh
        </Button>
      }
      onClose={onClose}
      onSubmit={() => void run()}
    >
      <InlineError>{error}</InlineError>
      {eligible.length === 0 ? (
        <>
          <div className="text-[13px] text-ink-2">No transactions ready for processing found.</div>
          <Muted>Complete signing for transactions before processing.</Muted>
        </>
      ) : (
        <>
          {eligible.length > 1 && (
            <>
              <div className="text-[13px] font-semibold">{`Available Transactions (${eligible.length})`}</div>
              <div role="radiogroup" className="flex flex-col gap-2">
                {eligible.map((tx) => {
                  const group = groupOf(tx);
                  return (
                    <label key={tx.id} className="flex cursor-pointer items-start gap-3 rounded-control bg-chip px-3 py-3 text-[13px]">
                      <input
                        type="radio"
                        name="combine-tx"
                        className="mt-1"
                        checked={selected?.id === tx.id}
                        disabled={busy}
                        onChange={() => setSelectedId(tx.id)}
                      />
                      <div className="flex min-w-0 flex-1 flex-col gap-1">
                        <div className="font-semibold break-all">{`${tx.id} (${group?.name})`}</div>
                        <Muted>{`${signatureProgress(tx, group?.m ?? 0)} signatures •${coin(sats(tx.amount))}`}</Muted>
                        <Muted>{`To: ${tx.destination}`}</Muted>
                      </div>
                    </label>
                  );
                })}
              </div>
            </>
          )}
          {selected && details(selected)}
          {password.field}
          <Button type="submit" busy={busy} className="self-start">
            {selected?.status === TxStatus.READY_TO_COMBINE ? 'Combine & Broadcast' : 'Broadcast'}
          </Button>
        </>
      )}
    </Dialog>
  );
}

export function VoidDraftDialog({
  tx,
  coin,
  onClose,
  onDone,
}: {
  tx: MultisigTransaction;
  coin: Coin;
  onClose: () => void;
  onDone: () => void;
}) {
  const clients = useMultisigClients();
  const password = useWalletPassword('void-password', true);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const submit = async () => {
    const options = password.take();
    setBusy(true);
    setError(null);
    try {
      await updateStatus(clients, tx.id, TxStatus.VOIDED, options);
      onDone();
      onClose();
    } catch (err) {
      setError(`Failed to void draft: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Dialog title="Void Draft" onClose={onClose} onSubmit={() => void submit()}>
      <DetailGroup>
        <DetailLine label="ID" value={tx.id} />
        <DetailLine label="Amount" value={coin(sats(tx.amount))} />
      </DetailGroup>
      <div className="flex flex-col gap-2">
        {password.field}
        <InlineError>{error}</InlineError>
      </div>
      <Button type="submit" variant="danger" busy={busy} className="w-full">
        Void Draft
      </Button>
    </Dialog>
  );
}
