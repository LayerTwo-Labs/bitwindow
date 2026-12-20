'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useEffect, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { BackLink, ConfirmDialog, MarketAvatar, Segments, SentNote } from '@/components/truthcoin-parts';
import { Button, Card, cx, DetailGroup, DetailLine, FieldLabel, InlineError, RowMenu, TextInput } from '@/components/ui';
import { formatSubunits } from '@/lib/format';
import { type Slot, slotLabel, truthcoinPath } from '@/lib/truthcoin';
import {
  type CreateForm,
  canCreate,
  type DecisionType,
  decisionTypes,
  dimensionsJson,
  draftError,
  type InitialLiquidity,
  isBlank,
  type LiquidityMethod,
  listingFeeSats,
  marketOutcomeCount,
  type NewDecisionDraft,
  newDraft,
  type OpenPeriod,
  parseFeePercent,
  parseInitialLiquidity,
  parseOpenPeriods,
  parseSats,
  periodLabel,
  previewMeta,
  subsidySats,
  usedDrafts,
} from '@/lib/truthcoin-create';
import { truthcoinKey, useSlots, useTruthcoin } from '@/lib/truthcoin-queries';

const sats = (value: number) => formatSubunits(value, 'sats');

const nextSteps = [
  'The market opens as soon as the block confirms.',
  'A trade moves the price of every outcome.',
  'Votecoin holders answer the decision in its voting period.',
  'The market pays out after the tally.',
];

const feePresets = [0.5, 1.0, 2.0];

function useOpenPeriods() {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('openPeriods'),
    queryFn: async () => parseOpenPeriods((await client.listOpenPeriods({})).periodsJson),
  });
}

const selectClass = 'h-10 w-full min-w-0 rounded-control border border-line bg-surface px-3 text-[16px] text-ink sm:text-[14px]';

/** The form that creates a market: question, decisions, liquidity, and a preview with the cost. */
export function MarketCreate() {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const slots = useSlots();
  const periods = useOpenPeriods();
  const [title, setTitle] = useState('');
  const [description, setDescription] = useState('');
  const [existingIds, setExistingIds] = useState<string[]>([]);
  const [drafts, setDrafts] = useState<NewDecisionDraft[]>([newDraft(0, null)]);
  const nextKey = useRef(1);
  const [method, setMethod] = useState<LiquidityMethod>('initial');
  const [liquidity, setLiquidity] = useState('100000');
  const [beta, setBeta] = useState('7.0');
  const [tradingFee, setTradingFee] = useState('0.5');
  const [preview, setPreview] = useState<InitialLiquidity | null>(null);
  const calculation = useRef(0);
  const [calcError, setCalcError] = useState<string | null>(null);
  const [confirming, setConfirming] = useState(false);
  const [txid, setTxid] = useState<string | null>(null);

  const openPeriods = periods.data ?? [];
  const firstPeriod = openPeriods[0]?.periodIndex ?? null;
  useEffect(() => {
    if (firstPeriod !== null) {
      setDrafts((ds) => (ds.some((d) => d.periodIndex === null) ? ds.map((d) => (d.periodIndex === null ? { ...d, periodIndex: firstPeriod } : d)) : ds));
    }
  }, [firstPeriod]);

  const claimed = (slots.data ?? []).filter((s) => s.decision !== null);
  const existing = existingIds.flatMap((id) => claimed.filter((s) => s.id === id).slice(0, 1));
  const addable = claimed.filter((s) => !existingIds.includes(s.id));
  const form: CreateForm = { title, description, existingIds, drafts, method, liquidity, beta, tradingFee, preview };
  const used = usedDrafts(drafts);
  const hasDimensions = existingIds.length > 0 || used.length > 0;
  const outcomes = marketOutcomeCount(existingIds, claimed, drafts);
  const listingFee = listingFeeSats(drafts, openPeriods);
  const subsidy = subsidySats(form);
  const total = subsidy === null ? null : subsidy + listingFee;
  const feePercent = parseFeePercent(tradingFee);

  const inputsChanged = () => {
    calculation.current++;
    setPreview(null);
  };
  const changeDraft = (key: number, change: Partial<NewDecisionDraft>, invalidates = true) => {
    setDrafts((ds) => ds.map((d) => (d.key === key ? { ...d, ...change } : d)));
    if (invalidates) {
      inputsChanged();
    }
  };
  const calculate = async () => {
    const request = ++calculation.current;
    const value = method === 'beta' ? Number.parseFloat(beta) || 7.0 : 7.0;
    try {
      const response = await client.calculateInitialLiquidity({ beta: value, numOutcomes: outcomes });
      if (request === calculation.current) {
        setPreview(parseInitialLiquidity(response.resultJson));
        setCalcError(null);
      }
    } catch (err) {
      if (request === calculation.current) {
        setCalcError(errorText(err));
      }
    }
  };
  const reset = () => {
    setTitle('');
    setDescription('');
    setExistingIds([]);
    setDrafts([newDraft(nextKey.current++, firstPeriod)]);
    inputsChanged();
  };

  const question = (
    <Card className="flex flex-col gap-3 p-4">
      <h2 className="text-[15px] font-semibold">Question</h2>
      <div>
        <FieldLabel htmlFor="create-title">Title</FieldLabel>
        <TextInput
          id="create-title"
          placeholder="Will the coin price close above 200,000 dollars on 31 December 2027?"
          value={title}
          onChange={(e) => setTitle(e.target.value)}
        />
      </div>
      <div>
        <FieldLabel htmlFor="create-description">Resolution text</FieldLabel>
        <textarea
          id="create-description"
          rows={4}
          placeholder="State the source and the exact condition a voter reads."
          value={description}
          onChange={(e) => setDescription(e.target.value)}
          className="w-full resize-y rounded-control bg-sunken px-4 py-2.5 text-[16px] text-ink outline-none focus:outline-2 focus:outline-offset-1 focus:outline-accent/60 sm:text-[14px]"
        />
      </div>
    </Card>
  );

  const decisions = (
    <Card className="flex flex-col gap-3 p-4">
      <h2 className="text-[15px] font-semibold">Decisions</h2>
      <select
        aria-label="Add Existing Decision"
        value=""
        onChange={(e) => {
          const id = e.target.value;
          if (id && !existingIds.includes(id)) {
            setExistingIds([...existingIds, id]);
            inputsChanged();
          }
        }}
        className={selectClass}
      >
        <option value="">{slots.isPending ? 'Decisions load' : 'Add Existing Decision'}</option>
        {addable.map((s) => (
          <option key={s.id} value={s.id}>{`${s.id}  ·  ${slotLabel(s)}`}</option>
        ))}
      </select>
      {existing.map((s) => (
        <ExistingDecisionRow
          key={s.id}
          slot={s}
          onRemove={() => {
            setExistingIds(existingIds.filter((id) => id !== s.id));
            inputsChanged();
          }}
        />
      ))}
      <InlineError>{slots.error ? `Failed to load slots: ${errorText(slots.error)}` : null}</InlineError>
      <InlineError>{periods.error ? `The open periods did not load: ${errorText(periods.error)}` : null}</InlineError>
      {drafts.map((d, i) => (
        <NewDecisionCard
          key={d.key}
          number={i + 1}
          draft={d}
          periods={openPeriods}
          periodsLoading={periods.isPending}
          removable={existingIds.length + drafts.length > 1}
          onChange={(change, invalidates) => changeDraft(d.key, change, invalidates)}
          onRemove={() => {
            setDrafts(drafts.filter((x) => x.key !== d.key));
            inputsChanged();
          }}
        />
      ))}
      <Button variant="secondary" className="self-start" onClick={() => setDrafts([...drafts, newDraft(nextKey.current++, firstPeriod)])}>
        Add New Decision
      </Button>
    </Card>
  );

  const liquidityCard = (
    <Card className="flex flex-col gap-3 p-4">
      <h2 className="text-[15px] font-semibold">Liquidity and fee</h2>
      <Segments
        label="Liquidity method"
        value={method}
        onChange={(m: LiquidityMethod) => {
          setMethod(m);
          inputsChanged();
        }}
        items={[
          { value: 'initial', label: 'Initial liquidity' },
          { value: 'beta', label: 'Advanced (β)' },
        ]}
      />
      <div className="flex flex-col gap-3 sm:flex-row sm:items-end">
        {method === 'initial' ? (
          <div className="min-w-0 flex-1">
            <FieldLabel htmlFor="create-liquidity">Initial liquidity (sats)</FieldLabel>
            <TextInput
              id="create-liquidity"
              inputMode="numeric"
              placeholder="100000"
              value={liquidity}
              onChange={(e) => {
                setLiquidity(e.target.value);
                inputsChanged();
              }}
            />
          </div>
        ) : (
          <div className="min-w-0 flex-1">
            <FieldLabel htmlFor="create-beta">Liquidity β</FieldLabel>
            <TextInput
              id="create-beta"
              inputMode="decimal"
              placeholder="7.0"
              value={beta}
              onChange={(e) => {
                setBeta(e.target.value);
                inputsChanged();
              }}
            />
          </div>
        )}
        <div className="min-w-0 flex-1">
          <FieldLabel htmlFor="create-fee">Trading fee (%)</FieldLabel>
          <TextInput id="create-fee" inputMode="decimal" placeholder="0.5" value={tradingFee} onChange={(e) => setTradingFee(e.target.value)} />
        </div>
        {method === 'beta' && (
          <Button variant="secondary" className="h-10 sm:flex-1" disabled={!hasDimensions} onClick={() => void calculate()}>
            Calculate cost
          </Button>
        )}
      </div>
      <p className="text-[12px] text-ink-2">
        {method === 'initial'
          ? 'You fund the market with this amount. More liquidity moves the price less per trade.'
          : 'β sets how fast the price moves. A higher β is steadier and costs more.'}
      </p>
      <div className="flex flex-wrap items-center gap-3">
        <span className="text-[12px] text-ink-2">Fee presets</span>
        <Segments
          label="Fee presets"
          value={feePresets.includes(feePercent) ? feePercent : null}
          onChange={(fee: number) => setTradingFee(fee.toFixed(1))}
          items={feePresets.map((fee) => ({ value: fee, label: `${fee.toFixed(1)}%` }))}
        />
      </div>
    </Card>
  );

  const previewCard = (
    <Card className="flex flex-col gap-3 p-4">
      <h2 className="text-[15px] font-semibold">Preview</h2>
      <div className="flex flex-col gap-2 rounded-control bg-chip p-3">
        <div className="flex items-start gap-3">
          <MarketAvatar title={title} size={32} />
          <div className="flex min-w-0 flex-1 flex-col gap-1">
            <div className="text-[15px] font-semibold break-words">{title.trim() === '' ? 'Your question shows here' : title.trim()}</div>
            <div className="text-[12px] text-ink-2">{previewMeta(form)}</div>
          </div>
        </div>
        <div className="flex text-[12px] text-ink-2">
          <span className="flex-1">0 volume</span>
          <span>new</span>
        </div>
      </div>
      <h3 className="text-[13px] font-semibold">Cost</h3>
      {preview === null && method === 'beta' && <p className="text-[12px] text-ink-2">Press calculate cost to read the subsidy.</p>}
      <DetailGroup>
        <DetailLine label="Liquidity subsidy" value={subsidy === null ? 'calculate first' : sats(subsidy)} />
        {preview && method === 'beta' && (
          <>
            <DetailLine label="Locked in the market" value={sats(preview.minTreasurySats)} />
            <DetailLine label="Outcomes" value={`${preview.numOutcomes}`} />
            <DetailLine label="Liquidity β" value={preview.beta.toFixed(2)} />
          </>
        )}
        {listingFee > 0 && <DetailLine label="Decision listing" value={sats(listingFee)} />}
        <DetailLine label="Network fee" value="1 sat/byte" />
        <DetailLine label="Total before network fee" value={total === null ? '—' : sats(total)} />
      </DetailGroup>
      <div className="flex flex-wrap items-center justify-between gap-x-2 gap-y-1">
        <span className="text-[13px] font-semibold">{total === null ? 'Total cost unknown' : `Total cost ${sats(total)}`}</span>
        <span className="text-[12px] text-ink-2">{total === null ? 'press calculate cost to read the subsidy' : 'your funding plus the miner fee'}</span>
      </div>
      <InlineError>{calcError}</InlineError>
      <Button className="w-full" disabled={!canCreate(form)} onClick={() => setConfirming(true)}>
        Create market
      </Button>
      <SentNote text="Market created." txid={txid} />
      <h3 className="text-[13px] font-semibold">What happens next</h3>
      <DetailGroup>
        {nextSteps.map((step, i) => (
          <div key={step} className="flex gap-2 text-[12px]">
            <span className="text-ink-2">{i + 1}</span>
            <span className="flex-1">{step}</span>
          </div>
        ))}
      </DetailGroup>
    </Card>
  );

  return (
    <div className="grid items-start gap-3 lg:grid-cols-[minmax(0,1fr)_380px] lg:grid-rows-[auto_auto_auto_auto_1fr] xl:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_380px]">
      <div className="flex flex-col gap-1 lg:col-start-1">
        <BackLink href={truthcoinPath('markets')} label="Markets" />
        <h1 className="text-[20px] leading-6 font-semibold">Create a market</h1>
        <p className="text-[12px] text-ink-2">A market needs a question, one or more decisions, and a liquidity subsidy.</p>
      </div>
      <div className="lg:col-start-1">{question}</div>
      <div className="lg:col-start-1 xl:col-start-2 xl:row-span-5 xl:row-start-1">{decisions}</div>
      <div className="lg:col-start-1">{liquidityCard}</div>
      <div className="lg:col-start-2 lg:row-span-5 lg:row-start-1 xl:col-start-3">{previewCard}</div>
      {confirming && (
        <ConfirmDialog
          title="Create market"
          action="Create"
          rows={[
            ['Question', title.trim()],
            ['Outcomes', `${outcomes}`],
            ['Trading fee', `${tradingFee}%`],
            ...(total === null ? [] : [['You pay', sats(total)] as [string, string]]),
          ]}
          onClose={() => setConfirming(false)}
          run={async (options) => {
            const response = await client.marketCreate(
              {
                title: title.trim(),
                description: description.trim(),
                dimensions: dimensionsJson(existingIds, drafts),
                beta: method === 'beta' ? Number.parseFloat(beta) : undefined,
                initialLiquidity: method === 'initial' ? BigInt(parseSats(liquidity)) : undefined,
                tradingFee: feePercent / 100,
                maxListingFeeSats: used.length === 0 ? undefined : BigInt(listingFee),
              },
              options,
            );
            setTxid(response.txid);
            reset();
            await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
          }}
        />
      )}
    </div>
  );
}

function ExistingDecisionRow({ slot, onRemove }: { slot: Slot; onRemove: () => void }) {
  return (
    <div className="flex items-center gap-3 rounded-control border border-line py-1 pr-1 pl-3 text-[13px]">
      <span className="shrink-0 text-ink-2">Existing decision</span>
      <span className="shrink-0 font-mono">{slot.id}</span>
      <span className="min-w-0 flex-1 truncate">{slotLabel(slot)}</span>
      <RowMenu label={`Remove decision ${slot.id}`} items={[{ label: 'Remove', onSelect: onRemove }]} />
    </div>
  );
}

function Field({ id, label, children }: { id: string; label: string; children: ReactNode }) {
  return (
    <div className="min-w-0">
      <FieldLabel htmlFor={id}>{label}</FieldLabel>
      {children}
    </div>
  );
}

function NewDecisionCard({
  number,
  draft,
  periods,
  periodsLoading,
  removable,
  onChange,
  onRemove,
}: {
  number: number;
  draft: NewDecisionDraft;
  periods: OpenPeriod[];
  periodsLoading: boolean;
  removable: boolean;
  onChange: (change: Partial<NewDecisionDraft>, invalidates?: boolean) => void;
  onRemove: () => void;
}) {
  const error = isBlank(draft) ? null : draftError(draft);
  const id = (field: string) => `decision-${draft.key}-${field}`;
  const text = (field: keyof NewDecisionDraft, label: string, placeholder: string) => (
    <Field id={id(field)} label={label}>
      <TextInput id={id(field)} placeholder={placeholder} value={draft[field] as string} onChange={(e) => onChange({ [field]: e.target.value })} />
    </Field>
  );
  return (
    <div className="flex flex-col gap-2.5 rounded-control border border-line p-3">
      <div className="flex items-center">
        <span className="flex-1 text-[13px] font-semibold">{`New decision #${number}`}</span>
        {removable && <RowMenu label={`Remove new decision ${number}`} items={[{ label: 'Remove', onSelect: onRemove }]} />}
      </div>
      <Field id={id('period')} label="Period">
        <select
          id={id('period')}
          value={draft.periodIndex === null ? '' : `${draft.periodIndex}`}
          onChange={(e) => e.target.value !== '' && onChange({ periodIndex: Number(e.target.value) }, false)}
          className={cx(selectClass, draft.periodIndex === null && 'text-ink-2')}
        >
          {draft.periodIndex === null && <option value="">{periodsLoading ? 'Periods load' : 'Pick a period'}</option>}
          {periods.map((p) => (
            <option key={p.periodIndex} value={`${p.periodIndex}`}>
              {periodLabel(p)}
            </option>
          ))}
        </select>
      </Field>
      <div className="flex flex-col">
        <span className="mb-2 text-[12px] font-semibold">Type</span>
        <Segments
          label={`Type of decision ${number}`}
          value={draft.type}
          onChange={(type: DecisionType) => onChange({ type })}
          items={decisionTypes}
        />
      </div>
      {text('header', 'Header', 'Decision-specific question')}
      {draft.type === 'binary' && (
        <>
          {text('option0Label', 'Option 0 label', 'No / False')}
          {text('option1Label', 'Option 1 label', 'Yes / True')}
        </>
      )}
      {draft.type === 'scaled' && (
        <>
          {text('min', 'Min', '0')}
          {text('max', 'Max', '1')}
          {text('increment', 'Increment', '1')}
        </>
      )}
      {draft.type === 'category' && text('optionLabels', 'Option labels', 'Red, Green, Blue')}
      <InlineError>{error}</InlineError>
    </div>
  );
}
