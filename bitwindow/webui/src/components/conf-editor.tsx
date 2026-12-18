'use client';

import { useQueryClient } from '@tanstack/react-query';
import Link from 'next/link';
import { useSearchParams } from 'next/navigation';
import { type ReactNode, useState } from 'react';
import { CaretLeftIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { Select as FieldSelect } from '@/components/news-parts';
import { Select, StepPage, Toggle } from '@/components/settings-ui';
import { Button, Card, cx, InlineError, TextInput } from '@/components/ui';
import { PasswordStep, withWalletPassword } from '@/components/wallet-password';
import { BitcoinConfService, type GetBitcoinConfigResponse } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { EnforcerConfService, type GetEnforcerConfigResponse } from '@/gen/orchestrator/v1/enforcer_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { type GetSidechainConfigResponse, SidechainConfService } from '@/gen/orchestrator/v1/sidechain_conf_pb';
import {
  applyBitcoinPreset,
  applyEnforcerPreset,
  type BitcoinConf,
  type BitcoinPreset,
  bitcoinConfErrors,
  bitcoinOptionHint,
  bitcoinOptionValue,
  bitcoinPresets,
  bitcoinRestartReason,
  diffLines,
  type EnforcerPreset,
  enforcerCliPreview,
  enforcerPresets,
  enforcerRestartReason,
  type FlatConf,
  hasSidechainConf,
  logLevels,
  optionSection,
  parseBitcoinConf,
  parseFlatConf,
  restartSubtitle,
  restartTitle,
  sameBitcoinConf,
  sameFlatConf,
  serializeBitcoinConf,
  serializeEnforcerConf,
  serializeSidechainConf,
  setBitcoinSetting,
  setFlatSetting,
  sidechainCliPreview,
  sidechainEndpointLabels,
} from '@/lib/conf';
import { type BitcoinConfOption, bitcoinConfOptions, type EnforcerConfOption, enforcerConfOptions } from '@/lib/conf-options';
import { usePhone } from '@/lib/phone';
import { useBinaries } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { chainPath, chainTitle } from '@/lib/sidechains';
import { settingsPath } from '@/lib/settings';
import { isWrongPassword } from '@/lib/wallet-setup';

type CallOptions = { headers?: Record<string, string> };

/** The conf file the "file" search parameter names: "bitcoin", "enforcer" or a sidechain. */
export function ConfEditorPage() {
  const file = useSearchParams().get('file') ?? '';
  if (file === 'bitcoin') {
    return <BitcoinConfEditor key={file} />;
  }
  if (file === 'enforcer') {
    return <EnforcerConfEditor key={file} />;
  }
  if (hasSidechainConf(file)) {
    return <SidechainConfEditor key={file} name={file} />;
  }
  return <InlineError>{`${file || 'This file'} has no configurator.`}</InlineError>;
}

type Opened<R> = { opts: CallOptions; data: R };

/** Reads a conf file only after the wallet password, and keeps the password while the page is open. */
function useSecretRead<R>(read: (opts: CallOptions) => Promise<R>) {
  const [opened, setOpened] = useState<Opened<R> | null>(null);
  const [refused, setRefused] = useState<string | null>(null);
  const open = async (password: string) => {
    setRefused(null);
    const opts = withWalletPassword(password);
    try {
      setOpened({ opts, data: await read(opts) });
    } catch (err) {
      setRefused(isWrongPassword(err) ? 'Incorrect password' : errorText(err));
    }
  };
  const refuse = (message: string) => {
    setOpened(null);
    setRefused(message);
  };
  return { opened, setOpened, refused, open, refuse };
}

/** Runs one call with the kept password. A refused password closes the page back to the password step. */
async function guarded(run: () => Promise<void>, refuse: (message: string) => void, fail: (message: string) => void) {
  try {
    await run();
  } catch (err) {
    if (isWrongPassword(err)) {
      refuse('Incorrect password');
      return;
    }
    fail(errorText(err));
  }
}

type Doc<C> = { original: C; working: C; raw: string | null };

function useDoc<C>(initial: C, serialize: (c: C) => string, same: (a: C, b: C) => boolean) {
  const [doc, setDoc] = useState<Doc<C>>({ original: initial, working: initial, raw: null });
  const originalText = serialize(doc.original);
  const text = doc.raw ?? serialize(doc.working);
  return {
    doc,
    text,
    originalText,
    dirty: doc.raw !== null ? doc.raw !== originalText : !same(doc.working, doc.original),
    load: (c: C) => setDoc({ original: c, working: c, raw: null }),
    setWorking: (c: C) => setDoc((d) => ({ ...d, working: c, raw: null })),
    setRaw: (raw: string, parsed: C) => setDoc((d) => ({ ...d, working: parsed, raw })),
    reset: () => setDoc((d) => ({ ...d, working: d.original, raw: null })),
  };
}

function EditorHeader({
  title,
  back,
  backLabel,
  children,
}: {
  title: string;
  back: string;
  backLabel: string;
  children: ReactNode;
}) {
  return (
    <Card className="flex shrink-0 flex-wrap items-center gap-x-3 gap-y-2 px-4 py-3">
      <Link
        href={back}
        aria-label={backLabel}
        title={backLabel}
        className="-m-2 flex h-11 w-11 shrink-0 items-center justify-center rounded-control text-ink-2 hover:text-ink sm:h-9 sm:w-9"
      >
        <CaretLeftIcon size={14} />
      </Link>
      <h1 className="min-w-0 flex-1 text-[16px] font-semibold sm:text-[18px]">{title}</h1>
      <div className="flex w-full flex-wrap items-center gap-2 sm:w-auto">{children}</div>
    </Card>
  );
}

function Note({ children }: { children: ReactNode }) {
  return <p className="shrink-0 rounded-control bg-chip px-3 py-[10px] text-[12px] text-ink-2">{children}</p>;
}

function PanelTitle({ children }: { children: ReactNode }) {
  return <div className="flex h-11 shrink-0 items-center gap-2 border-b border-line px-4 text-[13px] font-semibold">{children}</div>;
}

function ChangesPanel({ text, dirty, onText }: { text: string; dirty: boolean; onText: (text: string) => void }) {
  return (
    <div className="flex min-h-0 min-w-0 flex-1 flex-col">
      <PanelTitle>
        <span className="flex-1">Your Changes</span>
        <span className={cx('text-[12px] font-normal', dirty ? 'text-accent' : 'text-positive')}>
          {dirty ? '• Modified' : '• Saved'}
        </span>
      </PanelTitle>
      <textarea
        aria-label="Configuration"
        value={text}
        onChange={(e) => onText(e.target.value)}
        spellCheck={false}
        placeholder="Edit your configuration here..."
        className="min-h-[320px] w-full flex-1 resize-none bg-transparent p-4 font-mono text-[16px] leading-[1.4] text-ink outline-none placeholder:text-ink-2 sm:min-h-0 sm:text-[12px]"
      />
    </div>
  );
}

function DiffPanel({ original, working }: { original: string; working: string }) {
  const lines = diffLines(original.split('\n'), working.split('\n'));
  return (
    <div className="flex min-h-0 min-w-0 flex-1 flex-col">
      <PanelTitle>Diff</PanelTitle>
      {lines.length === 0 ? (
        <div className="m-auto p-4 text-[13px] text-ink-2">No changes to show</div>
      ) : (
        <div role="region" aria-label="Diff" className="min-h-0 flex-1 overflow-auto p-4 font-mono text-[12px] leading-[1.4]">
          {lines.map((l, i) => (
            <div
              // biome-ignore lint/suspicious/noArrayIndexKey: diff lines repeat
              key={i}
              data-kind={l.kind}
              className={cx(
                'min-h-[1.4em] whitespace-pre-wrap break-all',
                l.kind === 'added' && 'bg-positive/20 text-positive',
                l.kind === 'removed' && 'bg-negative/15 text-negative',
                l.kind === 'same' && 'text-ink-2',
              )}
            >
              {l.text}
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

function SearchBox({ value, onChange }: { value: string; onChange: (v: string) => void }) {
  return (
    <div className="shrink-0 border-b border-line p-2">
      <TextInput aria-label="Search config options" placeholder="Search config options" value={value} onChange={(e) => onChange(e.target.value)} />
    </div>
  );
}

function OptionField({
  label,
  tooltip,
  htmlFor,
  error,
  children,
}: {
  label: string;
  tooltip: string;
  htmlFor?: string;
  error?: string;
  children: ReactNode;
}) {
  return (
    <div className="flex flex-col gap-2 pb-4">
      <label htmlFor={htmlFor} title={tooltip} className="text-[13px] font-semibold">
        {label}
      </label>
      {children}
      <InlineError>{error}</InlineError>
    </div>
  );
}

function grouped<T extends { category: string; isUseful?: boolean; key: string }>(options: T[]) {
  const useful = new Map<string, T[]>();
  const rest = new Map<string, T[]>();
  for (const o of options) {
    const into = o.isUseful ? useful : rest;
    into.set(o.category, [...(into.get(o.category) ?? []), o]);
  }
  const regular = [...rest.keys()].sort().map((c) => ({
    category: c,
    options: (rest.get(c) ?? []).sort((a, b) => a.key.localeCompare(b.key)),
  }));
  return { useful: [...useful.entries()].map(([category, list]) => ({ category, options: list })), regular };
}

function matches(o: { key: string; description: string; tooltip: string }, query: string): boolean {
  const q = query.toLowerCase();
  return o.key.toLowerCase().includes(q) || o.description.toLowerCase().includes(q) || o.tooltip.toLowerCase().includes(q);
}

function OptionGroups<T extends { category: string; isUseful?: boolean; key: string }>({
  options,
  empty,
  field,
}: {
  options: T[];
  empty: string;
  field: (o: T) => ReactNode;
}) {
  if (options.length === 0) {
    return <div className="m-auto p-4 text-[13px] text-ink-2">{empty}</div>;
  }
  const { useful, regular } = grouped(options);
  return (
    <div className="flex min-h-0 flex-1 flex-col gap-6 overflow-y-auto p-4">
      {useful.length > 0 && (
        <section aria-label="Useful options" className="rounded-card border border-accent/30 bg-accent-subtle p-4">
          {useful.map((g) => (
            <div key={g.category} className="flex flex-col">
              <h3 className="mb-2 text-[16px] font-semibold text-accent">{g.category}</h3>
              {g.options.map(field)}
            </div>
          ))}
        </section>
      )}
      {regular.map((g) => (
        <section key={g.category} aria-label={g.category} className="rounded-card border border-line">
          <h3 className="rounded-t-card bg-chip px-3 py-2 text-[14px] font-semibold">{g.category}</h3>
          <div className="px-3 pt-4">{g.options.map(field)}</div>
        </section>
      ))}
    </div>
  );
}

function fieldId(key: string) {
  return `conf-option-${key}`;
}

function BitcoinOptionInput({
  option,
  value,
  onChange,
}: {
  option: BitcoinConfOption;
  value: string | undefined;
  onChange: (value: string | null) => void;
}) {
  const id = fieldId(option.key);
  switch (option.inputType) {
    case 'boolean':
      return <Toggle label={option.key} checked={value === '1' || value === 'true'} onChange={(on) => onChange(on ? '1' : '0')} />;
    case 'dropdown':
      return (
        <FieldSelect
          label={option.description}
          value={value !== undefined && option.values?.includes(value) ? value : null}
          placeholder={`Select ${option.description}`}
          options={(option.values ?? []).map((v) => ({ value: v, label: v }))}
          onChange={onChange}
        />
      );
    default:
      return (
        <TextInput
          id={id}
          value={value ?? ''}
          placeholder={bitcoinOptionHint(option)}
          inputMode={option.inputType === 'number' ? 'numeric' : option.inputType === 'bitcoinAmount' ? 'decimal' : undefined}
          onChange={(e) => onChange(e.target.value.trim() === '' ? null : e.target.value)}
          trailing={
            option.unit && (option.inputType === 'number' || option.inputType === 'bitcoinAmount') ? (
              <span className="shrink-0 text-[12px] text-ink-2">{option.unit}</span>
            ) : undefined
          }
        />
      );
  }
}

function RestartPage({ reason, opts, onClose, refuse }: { reason: string; opts: CallOptions; onClose: () => void; refuse: (m: string) => void }) {
  const orchestrator = useClient(OrchestratorService);
  const queryClient = useQueryClient();
  const [state, setState] = useState<'ready' | 'running' | 'done' | 'failed'>('ready');
  const [error, setError] = useState<string | null>(null);
  const [timing, setTiming] = useState<{ start: number; end: number | null } | null>(null);
  const start = async () => {
    setState('running');
    setError(null);
    const began = Date.now();
    setTiming({ start: began, end: null });
    try {
      await orchestrator.restartL1({}, opts);
    } catch (err) {
      setTiming({ start: began, end: Date.now() });
      if (isWrongPassword(err)) {
        refuse('Incorrect password');
        return;
      }
      setError(errorText(err));
      setState('failed');
      return;
    }
    setTiming({ start: began, end: Date.now() });
    setState('done');
    await queryClient.invalidateQueries();
  };
  return (
    <StepPage
      state={state}
      title={restartTitle(state)}
      subtitle={restartSubtitle(state, reason, error)}
      step={
        state === 'ready'
          ? undefined
          : {
              name: 'Restarting Bitcoin Core and Enforcer',
              active: state === 'running',
              done: state === 'done',
              ms: timing?.end ? timing.end - timing.start : null,
            }
      }
      onBack={onClose}
      backDisabled={state === 'running'}
      buttons={
        state === 'ready' ? (
          <>
            <Button variant="secondary" onClick={onClose}>
              Cancel
            </Button>
            <Button onClick={() => void start()}>Restart Now</Button>
          </>
        ) : state === 'done' ? (
          <Button onClick={onClose}>Continue</Button>
        ) : state === 'failed' ? (
          <Button variant="secondary" onClick={onClose}>
            Close
          </Button>
        ) : null
      }
    />
  );
}

type Tab = 'Changes' | 'Diff' | 'Options';

/** Three panels side by side, or one at a time with tabs on a phone. */
function Panels({ panels }: { panels: { tab: Tab; node: ReactNode; width?: string }[] }) {
  const phone = usePhone();
  const [tab, setTab] = useState<Tab>(panels[0].tab);
  if (phone) {
    const shown = panels.find((p) => p.tab === tab) ?? panels[0];
    return (
      <div className="flex min-h-0 flex-1 flex-col gap-3">
        <div role="tablist" aria-label="Editor panels" className="flex shrink-0 gap-[22px] border-b border-line px-1">
          {panels.map((p) => (
            <button
              key={p.tab}
              type="button"
              role="tab"
              aria-selected={p.tab === shown.tab}
              onClick={() => setTab(p.tab)}
              className={cx('relative h-11 shrink-0 text-[13px]', p.tab === shown.tab ? 'text-ink' : 'text-ink-2')}
            >
              {p.tab}
              {p.tab === shown.tab && <span className="absolute right-0 bottom-0 left-0 h-[2px] rounded-full bg-accent/60" />}
            </button>
          ))}
        </div>
        <Card className="flex min-h-[420px] flex-1 flex-col overflow-hidden">{shown.node}</Card>
      </div>
    );
  }
  return (
    <Card className="flex min-h-[420px] flex-1 divide-x divide-line overflow-hidden">
      {panels.map((p) => (
        <div key={p.tab} className={cx('flex min-h-0 min-w-0 flex-col', p.width ?? 'flex-1')}>
          {p.node}
        </div>
      ))}
    </Card>
  );
}

const settingsBack = settingsPath('network');

function BitcoinConfEditor() {
  const conf = useClient(BitcoinConfService);
  const read = useSecretRead((opts) => conf.getBitcoinConfig({}, opts));
  if (!read.opened) {
    return (
      <div className="flex flex-col gap-3">
        <EditorHeader title="Conf File Configurator" back={settingsBack} backLabel="Back to settings">
          {null}
        </EditorHeader>
        <PasswordStep title="Open bitcoin.conf" id="conf-password" error={read.refused} onOpen={read.open} />
      </div>
    );
  }
  return (
    <BitcoinEditorBody
      opened={read.opened}
      onReloaded={(data) => read.setOpened((o) => (o ? { ...o, data } : o))}
      refuse={read.refuse}
    />
  );
}

function BitcoinEditorBody({
  opened,
  onReloaded,
  refuse,
}: {
  opened: Opened<GetBitcoinConfigResponse>;
  onReloaded: (data: GetBitcoinConfigResponse) => void;
  refuse: (message: string) => void;
}) {
  const conf = useClient(BitcoinConfService);
  const queryClient = useQueryClient();
  const { opts, data } = opened;
  const doc = useDoc<BitcoinConf>(parseBitcoinConf(data.configContent), serializeBitcoinConf, sameBitcoinConf);
  const [preset, setPreset] = useState<BitcoinPreset | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [search, setSearch] = useState('');
  const [restart, setRestart] = useState(false);
  const errors = bitcoinConfErrors(doc.doc.working);
  const firstError = errors.values().next().value ?? null;
  const locked = data.hasPrivateConf;

  const save = async (): Promise<boolean> => {
    if (firstError) {
      setError(firstError);
      return false;
    }
    setBusy(true);
    setError(null);
    let ok = false;
    await guarded(
      async () => {
        await conf.writeBitcoinConfig({ configContent: doc.text }, opts);
        const fresh = await conf.getBitcoinConfig({}, opts);
        onReloaded(fresh);
        doc.load(parseBitcoinConf(fresh.configContent));
        setPreset(null);
        ok = true;
        await queryClient.invalidateQueries();
      },
      refuse,
      (m) => setError(`Failed to save configuration: ${m}`),
    );
    setBusy(false);
    return ok;
  };

  const apply = async () => {
    if (doc.dirty && !(await save())) {
      return;
    }
    setRestart(true);
  };

  if (restart) {
    return <RestartPage reason={bitcoinRestartReason} opts={opts} onClose={() => setRestart(false)} refuse={refuse} />;
  }

  const update = (key: string, value: string | null) => {
    doc.setWorking(setBitcoinSetting(doc.doc.working, key, value, optionSection(doc.doc.working, key, data.network)));
    setPreset(null);
  };
  const options = search ? bitcoinConfOptions.filter((o) => matches(o, search)) : bitcoinConfOptions;

  return (
    <div className="flex min-h-0 flex-1 flex-col gap-3">
      <EditorHeader title="Conf File Configurator" back={settingsBack} backLabel="Back to settings">
        <FieldSelect
          label="Preset"
          className="w-full sm:w-[200px]"
          value={preset}
          placeholder="Load a preset..."
          options={bitcoinPresets}
          onChange={(p) => {
            doc.setWorking(applyBitcoinPreset(doc.doc.working, doc.doc.original, p, data.network));
            setPreset(p);
          }}
        />
        <Button variant="secondary" disabled={!doc.dirty || busy} onClick={() => {
              doc.reset();
              setPreset(null);
            }}>
          Reset
        </Button>
        <Button variant="secondary" busy={busy} disabled={!doc.dirty || locked} onClick={() => void save()}>
          Save
        </Button>
        <Button busy={busy} disabled={locked} onClick={() => void apply()}>
          Apply
        </Button>
      </EditorHeader>
      {locked && <Note>{`Your own bitcoin.conf file controls Bitcoin Core. Edit ${data.configPath} instead.`}</Note>}
      <InlineError>{error}</InlineError>
      <Panels
        panels={[
          {
            tab: 'Changes',
            node: <ChangesPanel text={doc.text} dirty={doc.dirty} onText={(t) => {
              doc.setRaw(t, parseBitcoinConf(t));
              setPreset(null);
            }} />,
          },
          { tab: 'Diff', node: <DiffPanel original={doc.originalText} working={doc.text} /> },
          {
            tab: 'Options',
            width: 'w-[350px] shrink-0',
            node: (
              <>
                <SearchBox value={search} onChange={setSearch} />
                <OptionGroups
                  options={options}
                  empty="No options match your filters"
                  field={(o) => (
                    <OptionField key={o.key} label={o.description} tooltip={o.tooltip} htmlFor={fieldId(o.key)} error={errors.get(o.key)}>
                      <BitcoinOptionInput option={o} value={bitcoinOptionValue(doc.doc.working, o.key, data.network)} onChange={(v) => update(o.key, v)} />
                    </OptionField>
                  )}
                />
              </>
            ),
          },
        ]}
      />
    </div>
  );
}

type EnforcerOpened = { enforcer: GetEnforcerConfigResponse; esploraUrl: string };

function EnforcerConfEditor() {
  const enforcer = useClient(EnforcerConfService);
  const bitcoin = useClient(BitcoinConfService);
  const read = useSecretRead<EnforcerOpened>(async (opts) => {
    const res = await enforcer.getEnforcerConfig({}, opts);
    const btc = await bitcoin.getBitcoinConfig({}, opts);
    return { enforcer: res, esploraUrl: btc.esploraUrl };
  });
  if (!read.opened) {
    return (
      <div className="flex flex-col gap-3">
        <EditorHeader title="Enforcer Conf Configurator" back={settingsBack} backLabel="Back to settings">
          {null}
        </EditorHeader>
        <PasswordStep title="Open the enforcer conf" id="conf-password" error={read.refused} onOpen={read.open} />
      </div>
    );
  }
  return (
    <EnforcerEditorBody
      opened={read.opened}
      onReloaded={(enforcerRes) => read.setOpened((o) => (o ? { ...o, data: { ...o.data, enforcer: enforcerRes } } : o))}
      refuse={read.refuse}
    />
  );
}

function EnforcerOptionInput({
  option,
  value,
  esploraUrl,
  onChange,
}: {
  option: EnforcerConfOption;
  value: string | undefined;
  esploraUrl: string;
  onChange: (value: string | null) => void;
}) {
  if (option.inputType === 'boolean') {
    return <Toggle label={option.key} checked={value === 'true' || value === '1'} onChange={(on) => onChange(on ? 'true' : 'false')} />;
  }
  if (option.inputType === 'select') {
    const values = option.values ?? [];
    return (
      <FieldSelect
        label={option.description}
        value={value !== undefined && values.includes(value) ? value : (option.defaultValue ?? null)}
        placeholder={`Select ${option.description}`}
        options={values.map((v) => ({ value: v, label: v }))}
        onChange={onChange}
      />
    );
  }
  const what = option.description.toLowerCase();
  const hint =
    option.inputType === 'url'
      ? esploraUrl
        ? `Default: ${esploraUrl}`
        : `Enter ${what}`
      : option.defaultValue !== undefined
        ? `Default: ${option.defaultValue}`
        : `Enter ${what}`;
  return (
    <TextInput
      id={fieldId(option.key)}
      value={value ?? ''}
      placeholder={hint}
      onChange={(e) => onChange(e.target.value.trim() === '' ? null : e.target.value)}
    />
  );
}

function EnforcerEditorBody({
  opened,
  onReloaded,
  refuse,
}: {
  opened: Opened<EnforcerOpened>;
  onReloaded: (data: GetEnforcerConfigResponse) => void;
  refuse: (message: string) => void;
}) {
  const client = useClient(EnforcerConfService);
  const { opts, data } = opened;
  const parse = (t: string) => parseFlatConf(t, true);
  const doc = useDoc<FlatConf>(parse(data.enforcer.configContent), serializeEnforcerConf, sameFlatConf);
  const [preset, setPreset] = useState<EnforcerPreset | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [search, setSearch] = useState('');
  const [restart, setRestart] = useState(false);

  const save = async (): Promise<boolean> => {
    setBusy(true);
    setError(null);
    let ok = false;
    await guarded(
      async () => {
        await client.writeEnforcerConfig({ configContent: doc.text }, opts);
        const fresh = await client.getEnforcerConfig({}, opts);
        onReloaded(fresh);
        doc.load(parse(fresh.configContent));
        setPreset(null);
        ok = true;
      },
      refuse,
      (m) => setError(`Failed to save configuration: ${m}`),
    );
    setBusy(false);
    return ok;
  };

  if (restart) {
    return <RestartPage reason={enforcerRestartReason} opts={opts} onClose={() => setRestart(false)} refuse={refuse} />;
  }

  const editable = enforcerConfOptions.filter((o) => !o.isReadOnly);
  const options = search ? editable.filter((o) => matches(o, search)) : editable;
  return (
    <div className="flex min-h-0 flex-1 flex-col gap-3">
      <EditorHeader title="Enforcer Conf Configurator" back={settingsBack} backLabel="Back to settings">
        <FieldSelect
          label="Preset"
          className="w-full sm:w-[200px]"
          value={preset}
          placeholder="Load a preset..."
          options={enforcerPresets}
          onChange={(p) => {
            doc.setWorking(applyEnforcerPreset(doc.doc.working, doc.doc.original, p));
            setPreset(p);
          }}
        />
        <Button variant="secondary" disabled={!doc.dirty || busy} onClick={() => {
              doc.reset();
              setPreset(null);
            }}>
          Reset
        </Button>
        <Button variant="secondary" busy={busy} disabled={!doc.dirty} onClick={() => void save()}>
          Save
        </Button>
        <Button busy={busy} onClick={() => void (async () => (!doc.dirty || (await save())) && setRestart(true))()}>
          Apply
        </Button>
      </EditorHeader>
      <Note>
        The Enforcer does not read from a config file. These settings are converted to CLI arguments when the Enforcer starts.
        Restart the Enforcer after saving for changes to take effect.
      </Note>
      <InlineError>{error}</InlineError>
      <Panels
        panels={[
          {
            tab: 'Changes',
            node: <ChangesPanel text={doc.text} dirty={doc.dirty} onText={(t) => {
              doc.setRaw(t, parse(t));
              setPreset(null);
            }} />,
          },
          { tab: 'Diff', node: <DiffPanel original={doc.originalText} working={doc.text} /> },
          {
            tab: 'Options',
            width: 'w-[350px] shrink-0',
            node: (
              <>
                <SearchBox value={search} onChange={setSearch} />
                <OptionGroups
                  options={options}
                  empty="No options match your search"
                  field={(o) => (
                    <OptionField key={o.key} label={o.description} tooltip={o.tooltip} htmlFor={fieldId(o.key)}>
                      <EnforcerOptionInput
                        option={o}
                        value={doc.doc.working.settings.get(o.key)}
                        esploraUrl={data.esploraUrl}
                        onChange={(v) => {
                          doc.setWorking(setFlatSetting(doc.doc.working, o.key, v));
                          setPreset(null);
                        }}
                      />
                    </OptionField>
                  )}
                />
              </>
            ),
          },
        ]}
      />
      <CliPreview text={enforcerCliPreview(data.enforcer.cliArgs)} />
    </div>
  );
}

function CliPreview({ text }: { text: string }) {
  return (
    <Card className="flex shrink-0 flex-col gap-1 px-4 py-3">
      <span className="text-[12px] font-semibold text-ink-2">CLI Preview:</span>
      <code className="font-mono text-[12px] break-all select-text">{text}</code>
    </Card>
  );
}

function SidechainConfEditor({ name }: { name: string }) {
  const client = useClient(SidechainConfService);
  const binary = useBinaries().data?.find((b) => b.name === name);
  const appName = binary ? chainTitle(binary) : name;
  const read = useSecretRead((opts) => client.getSidechainConfig({ sidechainName: name }, opts));
  const title = `${appName} Conf Configurator`;
  if (!read.opened) {
    return (
      <div className="flex flex-col gap-3">
        <EditorHeader title={title} back={chainPath(name)} backLabel={`Back to ${appName}`}>
          {null}
        </EditorHeader>
        <PasswordStep title={`Open the ${appName} conf`} id="conf-password" error={read.refused} onOpen={read.open} />
      </div>
    );
  }
  return (
    <SidechainEditorBody
      name={name}
      appName={appName}
      title={title}
      opened={read.opened}
      onReloaded={(data) => read.setOpened((o) => (o ? { ...o, data } : o))}
      refuse={read.refuse}
    />
  );
}

function SettingLine({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="flex min-h-11 items-center gap-3 border-b border-line">
      <span className="min-w-0 flex-1 text-[13px]">{label}</span>
      {children}
    </div>
  );
}

function SidechainEditorBody({
  name,
  appName,
  title,
  opened,
  onReloaded,
  refuse,
}: {
  name: string;
  appName: string;
  title: string;
  opened: Opened<GetSidechainConfigResponse>;
  onReloaded: (data: GetSidechainConfigResponse) => void;
  refuse: (message: string) => void;
}) {
  const client = useClient(SidechainConfService);
  const { opts, data } = opened;
  const serialize = (c: FlatConf) => serializeSidechainConf(c, appName);
  const doc = useDoc<FlatConf>(parseFlatConf(data.configContent), serialize, sameFlatConf);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const defaults = parseFlatConf(data.defaultConfig).settings;
  const working = doc.doc.working.settings;
  const endpoints = [...defaults.keys()].filter((k) => k in sidechainEndpointLabels);
  const set = (key: string, value: string | null) => doc.setWorking(setFlatSetting(doc.doc.working, key, value));

  const save = async () => {
    setBusy(true);
    setError(null);
    await guarded(
      async () => {
        await client.writeSidechainConfig({ sidechainName: name, configContent: doc.text }, opts);
        const fresh = await client.getSidechainConfig({ sidechainName: name }, opts);
        onReloaded(fresh);
        doc.load(parseFlatConf(fresh.configContent));
      },
      refuse,
      (m) => setError(`Failed to save configuration: ${m}`),
    );
    setBusy(false);
  };

  const endpointField = (key: string) => (
    <div key={key} className="flex flex-col gap-1 pb-3">
      <label htmlFor={fieldId(key)} className="text-[12px] text-ink-2">
        {sidechainEndpointLabels[key]}
      </label>
      <TextInput
        id={fieldId(key)}
        placeholder={sidechainEndpointLabels[key]}
        value={working.get(key) ?? defaults.get(key) ?? ''}
        onChange={(e) => set(key, e.target.value)}
      />
    </div>
  );

  return (
    <div className="flex min-h-0 flex-1 flex-col gap-3">
      <EditorHeader title={title} back={chainPath(name)} backLabel={`Back to ${appName}`}>
        <Button variant="secondary" disabled={busy} onClick={() => doc.setWorking(parseFlatConf(data.defaultConfig))}>
          Reset to Default
        </Button>
        <Button variant="secondary" disabled={!doc.dirty || busy} onClick={doc.reset}>
          Reset
        </Button>
        <Button busy={busy} disabled={!doc.dirty} onClick={() => void save()}>
          Save
        </Button>
      </EditorHeader>
      <Note>
        {`${appName} does not read from a config file. These settings are converted to CLI arguments when ${appName} starts. Restart ${appName} after saving for changes to take effect.`}
      </Note>
      <InlineError>{error}</InlineError>
      <Panels
        panels={[
          {
            tab: 'Changes',
            node: <ChangesPanel text={doc.text} dirty={doc.dirty} onText={(t) => doc.setRaw(t, parseFlatConf(t))} />,
          },
          {
            tab: 'Options',
            width: 'w-[400px] shrink-0',
            node: (
              <div className="flex min-h-0 flex-1 flex-col overflow-y-auto p-4">
                <h3 className="mb-2 text-[15px] font-semibold">Settings</h3>
                <SettingLine label="Network">
                  <span className="text-[13px] text-ink-2">{data.network}</span>
                </SettingLine>
                <SettingLine label="Headless Mode">
                  <Toggle label="Headless Mode" checked={working.get('headless') === 'true'} onChange={(on) => set('headless', String(on))} />
                </SettingLine>
                <SettingLine label="Log Level">
                  <Select
                    label="Log Level"
                    value={working.get('log-level') ?? 'DEBUG'}
                    options={logLevels.map((l) => ({ value: l, label: l }))}
                    onChange={(l) => set('log-level', l)}
                  />
                </SettingLine>
                {defaults.has('log-level-file') && (
                  <SettingLine label="Log Level (File)">
                    <Select
                      label="Log Level (File)"
                      value={working.get('log-level-file') ?? 'WARN'}
                      options={logLevels.map((l) => ({ value: l, label: l }))}
                      onChange={(l) => set('log-level-file', l)}
                    />
                  </SettingLine>
                )}
                <h3 className="mt-5 mb-2 text-[13px] font-semibold">Network Addresses</h3>
                {endpoints.filter((k) => !k.startsWith('mainchain-')).map(endpointField)}
                <h3 className="mt-5 mb-2 text-[13px] font-semibold">Mainchain Connection</h3>
                {endpoints.filter((k) => k.startsWith('mainchain-')).map(endpointField)}
              </div>
            ),
          },
        ]}
      />
      <CliPreview text={sidechainCliPreview(name, data.cliArgs)} />
    </div>
  );
}
