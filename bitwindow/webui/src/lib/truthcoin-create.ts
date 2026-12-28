import { list, num, obj, type Slot } from '@/lib/truthcoin';

/** One open period of list_open_periods_with_pricing. */
export type OpenPeriod = {
  periodIndex: number;
  /** Sats that the next claim in this period costs. */
  cheapestSats: number;
  cheapestTier: number;
  /** Unlocked slots left in each of the 5 tiers. */
  slotsByTier: number[];
};

export function parseOpenPeriods(json: string): OpenPeriod[] {
  return (json ? list(JSON.parse(json)) : []).map(obj).map((p) => ({
    periodIndex: num(p.period_index),
    cheapestSats: num(p.cheapest_available_slot_sats),
    cheapestTier: num(p.cheapest_available_tier),
    slotsByTier: list(p.slots_available_by_tier).map((s) => num(s)),
  }));
}

export function periodLabel(period: OpenPeriod): string {
  const left = period.slotsByTier[period.cheapestTier] ?? 0;
  return `Period ${period.periodIndex} · ${period.cheapestSats} sats · ${left} slots`;
}

export type DecisionType = 'binary' | 'scaled' | 'category';

export const decisionTypes: { value: DecisionType; label: string }[] = [
  { value: 'binary', label: 'Binary' },
  { value: 'scaled', label: 'Scaled' },
  { value: 'category', label: 'Category' },
];

/** The inputs of one "New decision" card. */
export type NewDecisionDraft = {
  key: number;
  periodIndex: number | null;
  type: DecisionType;
  header: string;
  option0Label: string;
  option1Label: string;
  min: string;
  max: string;
  increment: string;
  /** One text for each option of a category decision. */
  optionLabels: string[];
};

const defaultMin = '0';
const defaultMax = '1';
const defaultIncrement = '1';

export function newDraft(key: number, periodIndex: number | null): NewDecisionDraft {
  return {
    key,
    periodIndex,
    type: 'binary',
    header: '',
    option0Label: '',
    option1Label: '',
    min: defaultMin,
    max: defaultMax,
    increment: defaultIncrement,
    optionLabels: ['', ''],
  };
}

export function categoryLabels(draft: NewDecisionDraft): string[] {
  return draft.optionLabels.map((label) => label.trim()).filter((label) => label !== '');
}

/** A card the author did not touch adds no dimension. Only the fields of the picked type count. */
export function isBlank(draft: NewDecisionDraft): boolean {
  if (draft.header.trim() !== '') {
    return false;
  }
  switch (draft.type) {
    case 'binary':
      return draft.option0Label.trim() === '' && draft.option1Label.trim() === '';
    case 'scaled':
      return draft.min.trim() === defaultMin && draft.max.trim() === defaultMax && draft.increment.trim() === defaultIncrement;
    case 'category':
      return categoryLabels(draft).length === 0;
  }
}

/** Outcomes that the decision gives the market. */
export function draftOutcomeCount(draft: NewDecisionDraft): number {
  return draft.type === 'category' ? categoryLabels(draft).length : 2;
}

function parseNumber(text: string): number | null {
  const trimmed = text.trim();
  if (trimmed === '') {
    return null;
  }
  const value = Number(trimmed);
  return Number.isFinite(value) ? value : null;
}

/** The tolerance of is_step_aligned in truthcoin-dc, so the form refuses what the node refuses. */
export function isStepAligned(delta: number, step: number): boolean {
  const k = Math.round(delta / step);
  const tolerance = Math.max(Math.abs(step) * 1e-9, 1e-12);
  return Math.abs(delta - k * step) <= tolerance;
}

/** Why the node would refuse this card, or null when it fits. */
export function draftError(draft: NewDecisionDraft): string | null {
  if (draft.periodIndex === null) {
    return 'Pick a period.';
  }
  if (draft.header.trim() === '') {
    return 'Write a header.';
  }
  switch (draft.type) {
    case 'binary':
      return null;
    case 'scaled': {
      const low = parseNumber(draft.min);
      const high = parseNumber(draft.max);
      const step = parseNumber(draft.increment);
      if (low === null || high === null || step === null) {
        return 'Min, max and increment must be numbers.';
      }
      if (high <= low) {
        return 'Max must be more than min.';
      }
      if (step <= 0) {
        return 'The increment must be more than 0.';
      }
      if (!isStepAligned(high - low, step)) {
        return 'Max minus min must be a whole number of increments.';
      }
      return null;
    }
    case 'category':
      return categoryLabels(draft).length < 2 ? 'Write 2 or more option labels.' : null;
  }
}

/** The `new` DimensionInput that market_create takes. */
export function toDimension(draft: NewDecisionDraft): Record<string, unknown> {
  const dimension: Record<string, unknown> = {
    type: 'new',
    period_index: draft.periodIndex,
    decision_type: draft.type,
    header: draft.header.trim(),
  };
  switch (draft.type) {
    case 'binary': {
      const no = draft.option0Label.trim();
      const yes = draft.option1Label.trim();
      if (no !== '') {
        dimension.option_0_label = no;
      }
      if (yes !== '') {
        dimension.option_1_label = yes;
      }
      break;
    }
    case 'scaled':
      dimension.min = Number(draft.min.trim());
      dimension.max = Number(draft.max.trim());
      dimension.increment = Number(draft.increment.trim());
      break;
    case 'category':
      dimension.option_labels = categoryLabels(draft);
      break;
  }
  return dimension;
}

/** The cards that the author filled in. */
export function usedDrafts(drafts: NewDecisionDraft[]): NewDecisionDraft[] {
  return drafts.filter((d) => !isBlank(d));
}

/** The DimensionInput JSON array of market_create: existing decisions first. */
export function dimensionsJson(existingIds: string[], drafts: NewDecisionDraft[]): string {
  return JSON.stringify([...existingIds.map((id) => ({ type: 'existing', id })), ...usedDrafts(drafts).map(toDimension)]);
}

/** Sats that the node charges to claim the new decisions, at the cheapest price of each picked period. */
export function listingFeeSats(drafts: NewDecisionDraft[], periods: OpenPeriod[]): number {
  return usedDrafts(drafts).reduce((sum, d) => sum + (periods.find((p) => p.periodIndex === d.periodIndex)?.cheapestSats ?? 0), 0);
}

/** Outcomes of the market: the product of the outcomes of each dimension. */
export function marketOutcomeCount(existingIds: string[], slots: Slot[], drafts: NewDecisionDraft[]): number {
  let count = 1;
  for (const id of existingIds) {
    const decision = slots.find((s) => s.id === id)?.decision;
    count *= decision?.kind === 'category' ? decision.options.length : 2;
  }
  for (const draft of usedDrafts(drafts)) {
    count *= draftOutcomeCount(draft);
  }
  return count;
}

/** The most outcomes that the node takes for one market. */
export const maxOutcomes = 256;

export function outcomeError(count: number): string | null {
  return count > maxOutcomes ? `A market holds at most ${maxOutcomes} outcomes. This one has ${count}.` : null;
}

/** One more decision at least doubles the outcomes. */
export function canAddDecision(count: number): boolean {
  return count * 2 <= maxOutcomes;
}

export type LiquidityMethod = 'initial' | 'beta';

/** The answer of calculate_initial_liquidity. */
export type InitialLiquidity = { beta: number; numOutcomes: number; initialLiquiditySats: number; minTreasurySats: number };

export function parseInitialLiquidity(json: string): InitialLiquidity {
  const r = obj(json ? JSON.parse(json) : {});
  return {
    beta: num(r.beta),
    numOutcomes: num(r.num_outcomes, 2),
    initialLiquiditySats: num(r.initial_liquidity_sats),
    minTreasurySats: num(r.min_treasury_sats),
  };
}

/** A whole number of sats in the text, or 0. */
export function parseSats(text: string): number {
  const trimmed = text.trim();
  return /^\d+$/.test(trimmed) ? Number(trimmed) : 0;
}

export function parseFeePercent(text: string): number {
  return parseNumber(text) ?? 0;
}

export type CreateForm = {
  title: string;
  description: string;
  existingIds: string[];
  drafts: NewDecisionDraft[];
  method: LiquidityMethod;
  liquidity: string;
  beta: string;
  tradingFee: string;
  preview: InitialLiquidity | null;
};

/** True when the node can take the market. Beta mode needs the calculated cost first. */
export function canCreate(form: CreateForm): boolean {
  if (form.title.trim() === '' || form.description.trim() === '') {
    return false;
  }
  const used = usedDrafts(form.drafts);
  if (form.existingIds.length === 0 && used.length === 0) {
    return false;
  }
  if (used.some((d) => draftError(d) !== null)) {
    return false;
  }
  if (form.method === 'beta') {
    if ((parseNumber(form.beta) ?? 0) <= 0 || form.preview === null) {
      return false;
    }
  } else if (parseSats(form.liquidity) <= 0) {
    return false;
  }
  return parseFeePercent(form.tradingFee) > 0;
}

/** "1 decision · β 7.0 · fee 0.5%". */
export function previewMeta(form: CreateForm): string {
  const count = form.existingIds.length + usedDrafts(form.drafts).length;
  const parts = [count === 0 ? 'No decision yet' : count === 1 ? '1 decision' : `${count} decisions`];
  if (form.method === 'beta') {
    parts.push(`β ${form.beta}`);
  }
  parts.push(`fee ${form.tradingFee}%`);
  return parts.join(' · ');
}

/** Sats that the author pays into the market maker. Beta mode knows it only after the calculation. */
export function subsidySats(form: CreateForm): number | null {
  return form.method === 'initial' ? parseSats(form.liquidity) : (form.preview?.initialLiquiditySats ?? null);
}
