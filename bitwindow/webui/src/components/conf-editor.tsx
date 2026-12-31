'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useCallback, useEffect, useId, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Field, FieldButton, FieldPair, Fields, Select } from '@/components/modern/field';
import { ListCard, MenuButton, Panel, ToolPage } from '@/components/modern/page';
import { Button, Card, CardError, Empty, FormError, PillTabs, SkeletonRows, Toggle, ValueRow } from '@/components/modern/parts';
import { StepPage } from '@/components/settings-ui';
import { cx, Button as UiButton } from '@/components/ui';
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
  type FlatConf,
  hasSidechainConf,
  logLevels,
  optionSection,
  parseBitcoinConf,
  parseFlatConf,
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
import { useSearchParams } from '@/lib/navigation';
import { usePhone } from '@/lib/phone';
import { useBinaries } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { restartSubtitle, restartTitle } from '@/lib/settings';
import { chainTitle } from '@/lib/sidechains';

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
  return (
    <ToolPage title="Conf File Configurator">
      <Card>
        <Empty>{`${file || 'This file'} has no configurator.`}</Empty>
      </Card>
    </ToolPage>
  );
}

/** The control of a ConfOption. A fixed option only shows its value. */
type ConfInput = 'toggle' | 'select' | 'number' | 'text' | 'fixed';

/** One setting of a conf file, with its value now. */
type ConfOption = {
  name: string;
  category: string;
  label: string;
  /** Empty for a setting that has no help. */
  help: string;
  /** Shows above the categories. */
  useful: boolean;
  input: ConfInput;
  hint: string;
  unit?: string;
  options?: string[];
  value: string | undefined;
  yes: string;
  no: string;
  error?: string;
  /** Null removes the setting from the file. */
  onChange?: (value: string | null) => void;
};

type ConfEditorProps = {
  title: string;
  editorHint: string;
  /** Null while there is no conf. */
  options: ConfOption[] | null;
  loading: boolean;
  /** Why the file could not load. */
  error?: string | null;
  onRetry?: () => void;
  saveError?: string | null;
  /** The saved file. Null while there is none. */
  original: string | null;
  working: string;
  changed: boolean;
  onEdit: (text: string) => void;
  presets?: { label: string; onSelect: () => void }[];
  preset?: string | null;
  onReset: () => void;
  onResetToDefault?: () => void;
  /** Null dims Save. */
  onSave: (() => void) | null;
  /** Null dims Apply. Undefined for a program that has no restart here. */
  onApply?: (() => void) | null;
  busy: boolean;
  note?: string;
  cliPreview?: string;
};

/** The useful settings, then the others by category. */
function sections(options: ConfOption[], query: string): [string, ConfOption[]][] {
  const q = query.trim().toLowerCase();
  const shown = options.filter((o) => [o.name, o.label, o.help].some((t) => t.toLowerCase().includes(q)));
  const useful = shown.filter((o) => o.useful);
  const others = shown.filter((o) => !o.useful).sort((a, b) => a.name.localeCompare(b.name));
  const categories = [...new Set(others.map((o) => o.category))].sort();
  return [
    ...(useful.length > 0 ? [['Common Settings', useful] as [string, ConfOption[]]] : []),
    ...categories.map((c): [string, ConfOption[]] => [c, others.filter((o) => o.category === c)]),
  ];
}

/** The width of the element at ref. */
function useWidth() {
  const ref = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(0);
  useEffect(() => {
    const el = ref.current;
    if (!el) {
      return;
    }
    const seen = new ResizeObserver(() => setWidth(el.clientWidth));
    seen.observe(el);
    return () => seen.disconnect();
  }, []);
  return { ref, width };
}

const twoColumnWidth = 820;

/** The editor of a conf file: a control for each setting, and the file as text beside them. */
function ConfEditor(props: ConfEditorProps) {
  const [query, setQuery] = useState('');
  const [help, setHelp] = useState<ConfOption | null>(null);
  const phone = usePhone();
  const { ref, width } = useWidth();
  const wide = !phone && width >= twoColumnWidth;
  const { options } = props;
  const shown = options ? sections(options, query) : [];
  const file = <ConfFile {...props} />;
  return (
    <div ref={ref} className="flex min-h-0 flex-1 flex-col">
      <ToolPage
        title={props.title}
        search={{ query, onQuery: setQuery, placeholder: 'Search config options' }}
        actions={
          props.onResetToDefault && (
            <MenuButton label="More actions" items={[{ label: 'Reset to Default', onSelect: props.onResetToDefault }]} />
          )
        }
        side={
          wide && (
            <Panel title="Your Changes" onClose={null} footer={<Buttons {...props} />}>
              {file}
            </Panel>
          )
        }
        panel={
          help && (
            <Panel title={help.label} onClose={() => setHelp(null)}>
              <p className="pb-2 text-[16px] leading-[1.35] whitespace-pre-wrap">{help.help}</p>
              <ValueRow label="Key" value={help.name} />
              <ValueRow label="Category" value={help.category} />
            </Panel>
          )
        }
      >
        {props.note && (
          <Card>
            <p className="text-[14px] leading-[1.35] text-ink-2">{props.note}</p>
          </Card>
        )}
        {!wide && (
          <Card title="Your Changes">
            <Fields>
              {file}
              <Buttons {...props} />
            </Fields>
          </Card>
        )}
        {options === null ? (
          <Card>{props.loading ? <SkeletonRows label="Loading the config" /> : <Empty>No config loaded</Empty>}</Card>
        ) : (
          shown.length === 0 && (
            <Card>
              <Empty>No options match your search</Empty>
            </Card>
          )
        )}
        {shown.map(([title, list]) => (
          <ListCard key={title} title={title} empty="">
            {list.map((o) => (
              <OptionRow key={o.name} option={o} onHelp={() => setHelp(o)} />
            ))}
          </ListCard>
        ))}
        {props.cliPreview !== undefined && (
          <Card title="CLI Preview">
            <code className="block font-mono text-[12px] leading-[1.5] break-all select-text">{props.cliPreview}</code>
          </Card>
        )}
      </ToolPage>
    </div>
  );
}

/** The preset, and the file as text or as its difference to the saved file. */
function ConfFile({ editorHint, original, working, changed, onEdit, presets = [], preset = null, error, onRetry }: ConfEditorProps) {
  const [diff, setDiff] = useState(false);
  const id = useId();
  return (
    <Fields>
      {presets.length > 0 && (
        <Select
          label="Preset"
          placeholder="Load a preset..."
          options={presets.map((p) => ({ value: p.label, label: p.label }))}
          selected={preset}
          onChange={(label) => presets.find((p) => p.label === label)?.onSelect()}
        />
      )}
      <div className="flex items-center gap-3">
        <div className="min-w-0 flex-1">
          <PillTabs
            tabs={[
              { id: 'file', label: 'File' },
              { id: 'diff', label: 'Diff' },
            ]}
            selected={diff ? 'diff' : 'file'}
            onChange={(tab) => setDiff(tab === 'diff')}
          />
        </div>
        {original !== null && (
          <span className={cx('shrink-0 text-[14px]', changed ? 'text-ink' : 'text-ink-2')}>{changed ? 'Modified' : 'Saved'}</span>
        )}
      </div>
      {diff ? (
        <Diff original={original} working={working} />
      ) : (
        <div>
          <label htmlFor={id} className="sr-only">
            Configuration
          </label>
          <Field id={id} value={working} onChange={onEdit} placeholder={editorHint} lines={16} mono disabled={original === null} />
        </div>
      )}
      {error && (
        <>
          <CardError error={error} />
          <Button label="Retry" secondary onClick={onRetry ?? null} />
        </>
      )}
    </Fields>
  );
}

function Diff({ original, working }: { original: string | null; working: string }) {
  if (original === null) {
    return <Empty>No config file loaded</Empty>;
  }
  return (
    <div role="region" aria-label="Diff" className="font-mono text-[12px] leading-[1.5]">
      {diffLines(original.split('\n'), working.split('\n')).map((l, i) => (
        <div
          // biome-ignore lint/suspicious/noArrayIndexKey: diff lines repeat
          key={i}
          data-kind={l.kind}
          className={cx(
            'min-h-[1.5em] whitespace-pre-wrap break-all',
            l.kind === 'added' && 'bg-positive/15 text-ink',
            l.kind === 'removed' && 'bg-negative/15 text-ink',
            l.kind === 'same' && 'text-ink-2',
          )}
        >
          {l.text}
        </div>
      ))}
    </div>
  );
}

function Buttons({ onApply, onReset, onSave, changed, busy, saveError }: ConfEditorProps) {
  return (
    <div className="flex flex-col gap-2">
      <FormError error={saveError} />
      {onApply !== undefined && <Button label="Apply" loading={busy} onClick={onApply} />}
      <FieldPair>
        <Button label="Reset" secondary onClick={changed && !busy ? onReset : null} />
        <Button label="Save" secondary={onApply !== undefined} loading={busy} onClick={onSave} />
      </FieldPair>
    </div>
  );
}

/** One setting: its name, its key, a help button and its control. */
function OptionRow({ option, onHelp }: { option: ConfOption; onHelp: () => void }) {
  const id = useId();
  const on = option.value === '1' || option.value === 'true';
  const title = (
    <div className="flex min-w-0 flex-1 flex-col">
      <label id={`${id}-label`} htmlFor={option.input === 'text' || option.input === 'number' ? id : undefined} className="line-clamp-2 text-[16px] leading-[1.25]">
        {option.label}
      </label>
      <span className="text-[14px] leading-[1.25] break-all text-ink-2">{option.name}</span>
    </div>
  );
  return (
    <div className="flex flex-col gap-2 py-2.5">
      <div className="flex items-center gap-3">
        {title}
        {option.help !== '' && <FieldButton icon="info" label={`Help for ${option.label}`} onClick={onHelp} />}
        {option.input === 'fixed' && <span className="text-[16px]">{option.value ?? '—'}</span>}
        {option.input === 'toggle' && (
          <button
            type="button"
            role="switch"
            aria-checked={on}
            aria-label={option.label}
            onClick={() => option.onChange?.(on ? option.no : option.yes)}
          >
            <Toggle on={on} />
          </button>
        )}
      </div>
      {option.input === 'select' && (
        <div role="group" aria-labelledby={`${id}-label`}>
          <Select
            options={(option.options ?? []).map((v) => ({ value: v, label: v }))}
            selected={option.value !== undefined && option.options?.includes(option.value) ? option.value : null}
            placeholder={option.hint}
            onChange={(v) => option.onChange?.(v)}
          />
        </div>
      )}
      {(option.input === 'text' || option.input === 'number') && (
        <Field
          id={id}
          value={option.value ?? ''}
          placeholder={option.hint}
          error={option.error}
          inputMode={option.input === 'number' ? 'decimal' : undefined}
          trailing={option.unit ? <span className="shrink-0 pr-1.5 text-[16px] text-ink-2">{option.unit}</span> : undefined}
          onChange={(v) => option.onChange?.(v.trim() === '' ? null : v)}
        />
      )}
    </div>
  );
}

/** Reads a conf file when the page opens, and again on retry. */
function useConfRead<R>(read: () => Promise<R>) {
  const [data, setData] = useState<R | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const readRef = useRef(read);
  const retry = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      setData(await readRef.current());
    } catch (err) {
      setError(errorText(err));
    }
    setLoading(false);
  }, []);
  useEffect(() => {
    void retry();
  }, [retry]);
  return { data, setData, error, loading, retry };
}

/** The editor while its file loads, or after the read failed. */
function Unread({ title, read, note }: { title: string; read: { error: string | null; loading: boolean; retry: () => Promise<void> }; note?: string }) {
  return (
    <ConfEditor
      title={title}
      editorHint=""
      options={null}
      loading={read.loading}
      error={read.error}
      onRetry={() => void read.retry()}
      original={null}
      working=""
      changed={false}
      onEdit={() => {}}
      onReset={() => {}}
      onSave={null}
      busy={false}
      note={note}
    />
  );
}

/** Runs one save and gives its error text. */
async function saved(run: () => Promise<void>): Promise<string | null> {
  try {
    await run();
    return null;
  } catch (err) {
    return `Failed to save configuration: ${errorText(err)}`;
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

function RestartPage({ reason, onClose }: { reason: string; onClose: () => void }) {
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
      await orchestrator.restartL1({});
    } catch (err) {
      setTiming({ start: began, end: Date.now() });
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
            <UiButton variant="secondary" onClick={onClose}>
              Cancel
            </UiButton>
            <UiButton onClick={() => void start()}>Restart Now</UiButton>
          </>
        ) : state === 'done' ? (
          <UiButton onClick={onClose}>Continue</UiButton>
        ) : state === 'failed' ? (
          <UiButton variant="secondary" onClick={onClose}>
            Close
          </UiButton>
        ) : null
      }
    />
  );
}

const bitcoinTitle = 'Conf File Configurator';

function BitcoinConfEditor() {
  const conf = useClient(BitcoinConfService);
  const read = useConfRead(() => conf.getBitcoinConfig({}));
  if (!read.data) {
    return <Unread title={bitcoinTitle} read={read} />;
  }
  return <BitcoinEditorBody data={read.data} onReloaded={read.setData} />;
}

function bitcoinInput(option: BitcoinConfOption): { input: ConfInput; hint: string } {
  switch (option.inputType) {
    case 'dropdown':
      return { input: 'select', hint: `Select ${option.description}` };
    case 'boolean':
      return { input: 'toggle', hint: '' };
    case 'number':
    case 'bitcoinAmount':
      return { input: 'number', hint: bitcoinOptionHint({ ...option, unit: undefined }) };
    default:
      return { input: 'text', hint: bitcoinOptionHint(option) };
  }
}

function BitcoinEditorBody({ data, onReloaded }: { data: GetBitcoinConfigResponse; onReloaded: (data: GetBitcoinConfigResponse) => void }) {
  const conf = useClient(BitcoinConfService);
  const queryClient = useQueryClient();
  const doc = useDoc<BitcoinConf>(parseBitcoinConf(data.configContent), serializeBitcoinConf, sameBitcoinConf);
  const [preset, setPreset] = useState<BitcoinPreset | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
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
    const failed = await saved(async () => {
      await conf.writeBitcoinConfig({ configContent: doc.text });
      const fresh = await conf.getBitcoinConfig({});
      onReloaded(fresh);
      doc.load(parseBitcoinConf(fresh.configContent));
      setPreset(null);
      await queryClient.invalidateQueries();
    });
    setError(failed);
    setBusy(false);
    return failed === null;
  };

  if (restart) {
    return <RestartPage reason={bitcoinRestartReason} onClose={() => setRestart(false)} />;
  }

  const options = bitcoinConfOptions.map((o): ConfOption => ({
    name: o.key,
    category: o.category,
    label: o.description,
    help: o.tooltip,
    useful: o.isUseful === true,
    ...bitcoinInput(o),
    unit: o.unit,
    options: o.values,
    value: bitcoinOptionValue(doc.doc.working, o.key, data.network),
    yes: '1',
    no: '0',
    error: errors.get(o.key),
    onChange: (value) => {
      doc.setWorking(setBitcoinSetting(doc.doc.working, o.key, value, optionSection(doc.doc.working, o.key, data.network)));
      setPreset(null);
    },
  }));

  return (
    <ConfEditor
      title={bitcoinTitle}
      editorHint="Edit your Bitcoin configuration here..."
      options={options}
      loading={false}
      saveError={error}
      original={doc.originalText}
      working={doc.text}
      changed={doc.dirty}
      onEdit={(t) => {
        doc.setRaw(t, parseBitcoinConf(t));
        setPreset(null);
      }}
      presets={bitcoinPresets.map((p) => ({
        label: p.label,
        onSelect: () => {
          doc.setWorking(applyBitcoinPreset(doc.doc.working, doc.doc.original, p.value, data.network));
          setPreset(p.value);
        },
      }))}
      preset={bitcoinPresets.find((p) => p.value === preset)?.label ?? null}
      onReset={() => {
        doc.reset();
        setPreset(null);
      }}
      onSave={doc.dirty && !locked ? () => void save() : null}
      onApply={
        locked
          ? null
          : () =>
              void (async () => {
                if (!doc.dirty || (await save())) {
                  setRestart(true);
                }
              })()
      }
      busy={busy}
      note={locked ? `Your own bitcoin.conf file controls Bitcoin Core. Edit ${data.configPath} instead.` : undefined}
    />
  );
}

type EnforcerRead = { enforcer: GetEnforcerConfigResponse; esploraUrl: string };

const enforcerTitle = 'Enforcer Conf Configurator';
const enforcerNote =
  'The Enforcer does not read from a config file. These settings are converted to CLI arguments when the Enforcer starts. Restart the Enforcer after saving for changes to take effect.';

function EnforcerConfEditor() {
  const enforcer = useClient(EnforcerConfService);
  const bitcoin = useClient(BitcoinConfService);
  const read = useConfRead<EnforcerRead>(async () => {
    const res = await enforcer.getEnforcerConfig({});
    const btc = await bitcoin.getBitcoinConfig({});
    return { enforcer: res, esploraUrl: btc.esploraUrl };
  });
  if (!read.data) {
    return <Unread title={enforcerTitle} read={read} note={enforcerNote} />;
  }
  const { data } = read;
  return (
    <EnforcerEditorBody data={data} onReloaded={(enforcerRes) => read.setData({ ...data, enforcer: enforcerRes })} />
  );
}

function enforcerInput(option: EnforcerConfOption): ConfInput {
  switch (option.inputType) {
    case 'boolean':
      return 'toggle';
    case 'select':
      return 'select';
    case 'number':
      return 'number';
    default:
      return 'text';
  }
}

function EnforcerEditorBody({ data, onReloaded }: { data: EnforcerRead; onReloaded: (data: GetEnforcerConfigResponse) => void }) {
  const client = useClient(EnforcerConfService);
  const parse = (t: string) => parseFlatConf(t, true);
  const doc = useDoc<FlatConf>(parse(data.enforcer.configContent), serializeEnforcerConf, sameFlatConf);
  const [preset, setPreset] = useState<EnforcerPreset | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const save = async () => {
    setBusy(true);
    setError(null);
    const failed = await saved(async () => {
      await client.writeEnforcerConfig({ configContent: doc.text });
      const fresh = await client.getEnforcerConfig({});
      onReloaded(fresh);
      doc.load(parse(fresh.configContent));
      setPreset(null);
    });
    setError(failed);
    setBusy(false);
  };

  const options = enforcerConfOptions
    .filter((o) => !o.isReadOnly)
    .map((o): ConfOption => {
      const value = doc.doc.working.settings.get(o.key);
      const fallback = o.inputType === 'url' ? data.esploraUrl || undefined : o.defaultValue;
      return {
        name: o.key,
        category: o.category,
        label: o.description,
        help: o.tooltip,
        useful: o.isUseful === true,
        input: enforcerInput(o),
        hint: fallback !== undefined ? `Default: ${fallback}` : `Enter ${o.description.toLowerCase()}`,
        options: o.values,
        value: o.inputType === 'select' ? (value ?? o.defaultValue) : value,
        yes: 'true',
        no: 'false',
        onChange: (v) => {
          doc.setWorking(setFlatSetting(doc.doc.working, o.key, v));
          setPreset(null);
        },
      };
    });

  return (
    <ConfEditor
      title={enforcerTitle}
      editorHint="Edit your Enforcer configuration here..."
      options={options}
      loading={false}
      saveError={error}
      original={doc.originalText}
      working={doc.text}
      changed={doc.dirty}
      onEdit={(t) => {
        doc.setRaw(t, parse(t));
        setPreset(null);
      }}
      presets={enforcerPresets.map((p) => ({
        label: p.label,
        onSelect: () => {
          doc.setWorking(applyEnforcerPreset(doc.doc.working, doc.doc.original, p.value));
          setPreset(p.value);
        },
      }))}
      preset={enforcerPresets.find((p) => p.value === preset)?.label ?? null}
      onReset={() => {
        doc.reset();
        setPreset(null);
      }}
      onSave={doc.dirty ? () => void save() : null}
      busy={busy}
      note={enforcerNote}
      cliPreview={enforcerCliPreview(data.enforcer.cliArgs)}
    />
  );
}

function sidechainNote(appName: string): string {
  return `${appName} does not read from a config file. These settings are converted to CLI arguments when ${appName} starts. Restart ${appName} after saving for changes to take effect.`;
}

function SidechainConfEditor({ name }: { name: string }) {
  const client = useClient(SidechainConfService);
  const binary = useBinaries().data?.find((b) => b.name === name);
  const appName = binary ? chainTitle(binary) : name;
  const read = useConfRead(() => client.getSidechainConfig({ sidechainName: name }));
  const title = `${appName} Conf Configurator`;
  if (!read.data) {
    return <Unread title={title} read={read} note={sidechainNote(appName)} />;
  }
  return <SidechainEditorBody name={name} appName={appName} title={title} data={read.data} onReloaded={read.setData} />;
}

function SidechainEditorBody({
  name,
  appName,
  title,
  data,
  onReloaded,
}: {
  name: string;
  appName: string;
  title: string;
  data: GetSidechainConfigResponse;
  onReloaded: (data: GetSidechainConfigResponse) => void;
}) {
  const client = useClient(SidechainConfService);
  const serialize = (c: FlatConf) => serializeSidechainConf(c, appName);
  const doc = useDoc<FlatConf>(parseFlatConf(data.configContent), serialize, sameFlatConf);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const defaults = parseFlatConf(data.defaultConfig).settings;
  const working = doc.doc.working.settings;

  const save = async () => {
    setBusy(true);
    setError(null);
    setError(
      await saved(async () => {
        await client.writeSidechainConfig({ sidechainName: name, configContent: doc.text });
        const fresh = await client.getSidechainConfig({ sidechainName: name });
        onReloaded(fresh);
        doc.load(parseFlatConf(fresh.configContent));
      }),
    );
    setBusy(false);
  };

  const option = (key: string, label: string, input: ConfInput, category = 'Settings', initial?: string): ConfOption => ({
    name: key,
    category,
    label,
    help: '',
    useful: category === 'Settings',
    input,
    hint: input === 'text' ? (initial ?? label) : label,
    options: input === 'select' ? logLevels : undefined,
    value: working.get(key) ?? (input === 'text' ? undefined : initial),
    yes: 'true',
    no: 'false',
    onChange: (value) => doc.setWorking(setFlatSetting(doc.doc.working, key, value)),
  });
  const options: ConfOption[] = [
    {
      name: 'network',
      category: 'Settings',
      label: 'Network',
      help: '',
      useful: true,
      input: 'fixed',
      hint: '',
      value: data.network,
      yes: '1',
      no: '0',
    },
    option('headless', 'Headless Mode', 'toggle'),
    option('log-level', 'Log Level', 'select', 'Settings', 'DEBUG'),
    ...(defaults.has('log-level-file') ? [option('log-level-file', 'Log Level (File)', 'select', 'Settings', 'WARN')] : []),
    ...Object.entries(sidechainEndpointLabels)
      .filter(([key]) => defaults.has(key))
      .map(([key, label]) =>
        option(key, label, 'text', key.startsWith('mainchain-') ? 'Mainchain Connection' : 'Network Addresses', defaults.get(key)),
      ),
  ];

  return (
    <ConfEditor
      title={title}
      editorHint=""
      options={options}
      loading={false}
      saveError={error}
      original={doc.originalText}
      working={doc.text}
      changed={doc.dirty}
      onEdit={(t) => doc.setRaw(t, parseFlatConf(t))}
      onReset={doc.reset}
      onResetToDefault={() => doc.setWorking(parseFlatConf(data.defaultConfig))}
      onSave={doc.dirty ? () => void save() : null}
      busy={busy}
      note={sidechainNote(appName)}
      cliPreview={sidechainCliPreview(name, data.cliArgs)}
    />
  );
}
