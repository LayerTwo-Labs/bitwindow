'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useEffect, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Field, FieldButton, FieldPair, Fields, Labelled, Select } from '@/components/modern/field';
import { OptionFields } from '@/components/modern/option-fields';
import { Panel, ToolPage, useBack } from '@/components/modern/page';
import { Button, Card, CardError, Done, FactRow, FormError, GroupTitle, Note, RoundButton, Row, ValueRow } from '@/components/modern/parts';
import { GreyText, noValue, TradeConfirm } from '@/components/modern/trade';

import { usePhone } from '@/lib/phone';
import { type Slot, slotLabel } from '@/lib/truthcoin';
import {
  type CreateForm,
  canAddDecision,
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
  maxOutcomes,
  type NewDecisionDraft,
  newDraft,
  type OpenPeriod,
  outcomeError,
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
import { useMoney } from '@/lib/unit';


const questionHint = 'Will the coin price close above 200,000 dollars on 31 December 2027?';
const resolutionHint = 'State the source and the exact condition a voter reads.';
const noQuestion = 'Your question shows here';
const calculateFirst = 'Press Calculate Cost to read the subsidy.';

const nextSteps = [
  'The market opens as soon as the block confirms.',
  'A trade moves the price of every outcome.',
  'Votecoin holders answer the decision in its voting period.',
  'The market pays out after the tally.',
];

const feePresets = [0.5, 1.0, 2.0];

const methods: { value: LiquidityMethod; label: string; help: string }[] = [
  {
    value: 'initial',
    label: 'Initial Liquidity',
    help: 'You fund the market with this amount. More liquidity moves the price less per trade.',
  },
  { value: 'beta', label: 'Advanced (β)', help: 'β sets how fast the price moves. A higher β is steadier and costs more.' },
];

/** A number as Dart writes a double, such as "1.0" and "0.5". */
function doubleText(value: number): string {
  return Number.isInteger(value) ? value.toFixed(1) : `${value}`;
}

function useOpenPeriods() {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('openPeriods'),
    queryFn: async () => parseOpenPeriods((await client.listOpenPeriods({})).periodsJson),
  });
}

/** The open panel: the preview, the form of one new decision, the confirm step, or the created market. */
type Shown =
  | { kind: 'preview' }
  | { kind: 'decision'; key: number; adds: boolean }
  | { kind: 'confirm' }
  | { kind: 'done'; txid: string }
  | null;

/** The Create a Market page: question, decisions, liquidity, and a panel with the cost. */
export function MarketCreate() {
  const { coin, ticker } = useMoney();
  const sats = (value: number | null) => (value === null ? noValue : coin(value));
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const back = useBack();
  const phone = usePhone();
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
  const [shown, setShown] = useState<Shown>(null);

  useEffect(() => {
    if (!window.matchMedia('(max-width: 639px)').matches) {
      setShown({ kind: 'preview' });
    }
  }, []);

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
  const tooMany = outcomeError(outcomes);
  const addAllowed = canAddDecision(outcomes);
  const listingFee = listingFeeSats(drafts, openPeriods);
  const subsidy = subsidySats(form);
  const total = subsidy === null ? null : subsidy + listingFee;
  const feePercent = parseFeePercent(tradingFee);
  const creatable = tooMany === null && canCreate(form);
  const showPreview = () => setShown({ kind: 'preview' });
  const afterDecision = () => (phone ? setShown(null) : showPreview());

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
  const addDecision = () => {
    const blank = drafts.find(isBlank);
    if (blank) {
      setShown({ kind: 'decision', key: blank.key, adds: true });
      return;
    }
    const draft = newDraft(nextKey.current++, firstPeriod);
    setDrafts([...drafts, draft]);
    setShown({ kind: 'decision', key: draft.key, adds: true });
  };
  const removeDraft = (key: number) => {
    if (shown?.kind === 'decision' && shown.key === key && !phone) {
      showPreview();
    }
    setDrafts(drafts.filter((d) => d.key !== key));
    inputsChanged();
  };
  const addExisting = (id: string) => {
    if (!existingIds.includes(id)) {
      setExistingIds([...existingIds, id]);
      inputsChanged();
    }
    afterDecision();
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
  const createMarket = async () => {
    if (!creatable) {
      throw new Error('The market changed. Check it again.');
    }
    const response = await client.marketCreate({
      title: title.trim(),
      description: description.trim(),
      dimensions: dimensionsJson(existingIds, drafts),
      beta: method === 'beta' ? Number.parseFloat(beta) : undefined,
      initialLiquidity: method === 'initial' ? BigInt(parseSats(liquidity)) : undefined,
      tradingFee: feePercent / 100,
      maxListingFeeSats: used.length === 0 ? undefined : BigInt(listingFee),
    });
    reset();
    setShown({ kind: 'done', txid: response.txid });
    await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
  };

  const editing = shown?.kind === 'decision' ? drafts.find((d) => d.key === shown.key) : undefined;
  let panel: ReactNode = null;
  if (shown?.kind === 'preview') {
    const trimmed = title.trim();
    const needsCost = method === 'beta' && preview === null;
    panel = (
      <Panel
        title="Preview"
        onClose={() => setShown(null)}
        footer={
          <>
            <FormError error={calcError} />
            {needsCost ? (
              <>
                <Note>{calculateFirst}</Note>
                <div className="pt-2">
                  <Button label="Calculate Cost" onClick={hasDimensions ? () => void calculate() : null} />
                </div>
              </>
            ) : (
              <Button label="Create Market" onClick={creatable ? () => setShown({ kind: 'confirm' }) : null} />
            )}
          </>
        }
      >
        <Row
          icon="scale"
          title={trimmed === '' ? noQuestion : trimmed}
          titleLines={4}
          subtitle={previewMeta(form)}
          trailing={null}
          onClick={null}
          dim={false}
        />
        <ValueRow label="Liquidity Subsidy" value={sats(subsidy)} />
        {method === 'beta' && <ValueRow label="Locked in the Market" value={sats(preview?.minTreasurySats ?? null)} />}
        <ValueRow label="Outcomes" value={hasDimensions ? `${outcomes}` : noValue} />
        <ValueRow label="Decision Listing" value={sats(listingFee)} />
        <ValueRow label="Network Fee" value="1 sat/byte" />
        <ValueRow label="Total Before Network Fee" value={sats(total)} />
      </Panel>
    );
  } else if (shown?.kind === 'decision' && editing) {
    panel = (
      <DecisionPanel
        draft={editing}
        adds={shown.adds}
        periods={openPeriods}
        periodsLoading={periods.isPending}
        periodsError={periods.error ? `The open periods did not load: ${errorText(periods.error)}` : null}
        addable={addable}
        slotsLoading={slots.isPending}
        canAdd={addAllowed}
        onAddExisting={addExisting}
        onChange={(change, invalidates) => changeDraft(editing.key, change, invalidates)}
        onClose={() => setShown(null)}
        onDone={afterDecision}
      />
    );
  } else if (shown?.kind === 'confirm') {
    panel = (
      <TradeConfirm
        title="Create Market"
        action="Create"
        rows={[
          ['Question', title.trim()],
          ['Outcomes', `${outcomes}`],
          ['Trading Fee', `${doubleText(feePercent)}%`],
          ...(total === null ? [] : [['You Pay', sats(total)] satisfies [string, string]]),
        ]}
        run={createMarket}
        onBack={showPreview}
      />
    );
  } else if (shown?.kind === 'done') {
    panel = (
      <Panel title="Create Market" onClose={() => setShown(null)} footer={<Button label="Done" onClick={back} />}>
        <Done title={`Market created: ${shown.txid.slice(0, 16)}`} />
      </Panel>
    );
  }

  const methodHelp = methods.find((m) => m.value === method)?.help;
  const selects = (
    <>
      <Select
        label="Method"
        options={methods}
        selected={method}
        onChange={(m) => {
          setMethod(m);
          inputsChanged();
        }}
      />
      <Select
        label="Fee Presets"
        options={feePresets.map((fee) => ({ value: fee, label: `${doubleText(fee)}%` }))}
        selected={feePresets.includes(feePercent) ? feePercent : null}
        onChange={(fee) => setTradingFee(doubleText(fee))}
      />
    </>
  );

  return (
    <ToolPage
      title="Create a Market"
      actions={<RoundButton icon="eye" label="Preview" onClick={showPreview} />}
      panel={panel}
    >
      <Card title="Question">
        <Fields>
          <GreyText>A market needs a question, one or more decisions, and a liquidity subsidy.</GreyText>
          <Field label="Title" value={title} onChange={setTitle} placeholder={questionHint} />
          <Field label="Resolution Text" value={description} onChange={setDescription} placeholder={resolutionHint} lines={3} />
        </Fields>
      </Card>
      <Card title="Decisions">
        <div className="flex flex-col">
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
          {used.map((d) => (
            <DraftRow key={d.key} draft={d} onEdit={() => setShown({ kind: 'decision', key: d.key, adds: false })} onRemove={() => removeDraft(d.key)} />
          ))}
          <CardError error={slots.error ? `Failed to load slots: ${errorText(slots.error)}` : null} />
          <CardError error={periods.error ? `The open periods did not load: ${errorText(periods.error)}` : null} />
          <CardError error={tooMany} />
          <Row
            icon="plus"
            title="Add New Decision"
            subtitle={addAllowed ? 'Existing or new, yes/no, options or a range' : `A market holds at most ${maxOutcomes} outcomes`}
            onClick={addAllowed ? addDecision : null}
          />
        </div>
      </Card>
      <Card title="Liquidity and Fee">
        <Fields>
          <FieldPair>
            {method === 'initial' ? (
              <Field
                label={`Initial Liquidity (${ticker.subunit})`}
                value={liquidity}
                onChange={(text) => {
                  setLiquidity(text.replace(/\D/g, ''));
                  inputsChanged();
                }}
                placeholder="100000"
                inputMode="numeric"
              />
            ) : (
              <Field
                label="Liquidity β"
                value={beta}
                onChange={(text) => {
                  setBeta(text);
                  inputsChanged();
                }}
                placeholder="7.0"
                inputMode="decimal"
              />
            )}
            <Field label="Trading Fee (%)" value={tradingFee} onChange={setTradingFee} placeholder="0.5" inputMode="decimal" />
          </FieldPair>
          {phone ? <Fields>{selects}</Fields> : <FieldPair>{selects}</FieldPair>}
          <GreyText>{methodHelp}</GreyText>
        </Fields>
      </Card>
      <Card title="What Happens Next">
        <ol className="flex flex-col gap-2">
          {nextSteps.map((step, i) => (
            <li key={step} className="flex items-start gap-3 text-[16px] leading-[1.25]">
              <span className="text-ink-2">{i + 1}</span>
              <span className="line-clamp-3 min-w-0 flex-1">{step}</span>
            </li>
          ))}
        </ol>
      </Card>
      {phone && <Button label="Preview" onClick={showPreview} />}
    </ToolPage>
  );
}

function ExistingDecisionRow({ slot, onRemove }: { slot: Slot; onRemove: () => void }) {
  return (
    <FactRow
      icon="badgeCheck"
      title={`Slot ${slot.id}`}
      subtitle={`Period ${slot.periodIndex} · ${slotLabel(slot)}`}
      trailing={<FieldButton icon="x" label="Remove" onClick={onRemove} />}
    />
  );
}

/** A new decision of the market. The remove button sits over the row, so that it is not inside the row button. */
function DraftRow({ draft, onEdit, onRemove }: { draft: NewDecisionDraft; onEdit: () => void; onRemove: () => void }) {
  const header = draft.header.trim();
  const typeLabel = decisionTypes.find((t) => t.value === draft.type)?.label;
  return (
    <div className="relative">
      <Row
        icon="badgeCheck"
        title={header === '' ? 'New Decision' : header}
        titleLines={2}
        subtitle={draftError(draft) ?? `${typeLabel} · Period ${draft.periodIndex}`}
        trailing={<span className="size-8 shrink-0" />}
        onClick={onEdit}
      />
      <div className="absolute top-1/2 right-0 -translate-y-1/2">
        <FieldButton icon="x" label="Remove" onClick={onRemove} />
      </div>
    </div>
  );
}

/** The form of one new decision. adds offers the claimed decisions too. */
function DecisionPanel({
  draft,
  adds,
  periods,
  periodsLoading,
  periodsError,
  addable,
  slotsLoading,
  canAdd,
  onAddExisting,
  onChange,
  onClose,
  onDone,
}: {
  draft: NewDecisionDraft;
  adds: boolean;
  periods: OpenPeriod[];
  periodsLoading: boolean;
  periodsError: string | null;
  addable: Slot[];
  slotsLoading: boolean;
  canAdd: boolean;
  onAddExisting: (id: string) => void;
  onChange: (change: Partial<NewDecisionDraft>, invalidates?: boolean) => void;
  onClose: () => void;
  onDone: () => void;
}) {
  const blank = isBlank(draft);
  const error = blank ? null : draftError(draft);
  const text = (field: 'header' | 'option0Label' | 'option1Label' | 'min' | 'max' | 'increment', label: string, placeholder: string) => (
    <Field label={label} value={draft[field]} onChange={(value) => onChange({ [field]: value })} placeholder={placeholder} />
  );
  const labels = draft.optionLabels;
  return (
    <Panel
      title={adds ? 'Add Decision' : 'New Decision'}
      onClose={onClose}
      footer={
        <>
          <FormError error={error} />
          <Button label="Done" onClick={blank || error !== null ? null : onDone} />
        </>
      }
    >
      {adds && (
        <>
          <Select
            label="Add Existing Decision"
            options={addable.map((s) => ({ value: s.id, label: `${s.id} · ${slotLabel(s)}` }))}
            selected={null}
            placeholder={slotsLoading ? 'Decisions load' : 'Select'}
            onChange={canAdd && addable.length > 0 ? onAddExisting : null}
          />
          <GroupTitle>New Decision</GroupTitle>
        </>
      )}
      <Fields>
        <Select
          label="Period"
          options={periods.map((p) => ({ value: p.periodIndex, label: periodLabel(p) }))}
          selected={draft.periodIndex}
          placeholder={periodsLoading ? 'Periods load' : 'Pick a period'}
          error={periodsError}
          onChange={periods.length === 0 ? null : (periodIndex) => onChange({ periodIndex }, false)}
        />
        <Select<DecisionType> label="Type" options={decisionTypes} selected={draft.type} onChange={(type) => onChange({ type })} />
        {text('header', 'Header', 'Decision-specific question')}
        {draft.type === 'binary' && (
          <>
            {text('option0Label', 'Option 0 Label', 'No / False')}
            {text('option1Label', 'Option 1 Label', 'Yes / True')}
          </>
        )}
        {draft.type === 'scaled' && (
          <>
            <FieldPair>
              {text('min', 'Min', '0')}
              {text('max', 'Max', '1')}
            </FieldPair>
            {text('increment', 'Increment', '1')}
          </>
        )}
        {draft.type === 'category' && (
          <Labelled label="Option Labels">
            <OptionFields
              labels={labels}
              onChange={(index, label) => onChange({ optionLabels: labels.map((l, i) => (i === index ? label : l)) })}
              onAdd={() => onChange({ optionLabels: [...labels, ''] }, false)}
              onRemove={(index) => onChange({ optionLabels: labels.filter((_, i) => i !== index) })}
            />
          </Labelled>
        )}
      </Fields>
    </Panel>
  );
}
