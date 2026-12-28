import { describe, expect, it } from 'vitest';
import { parseSlots } from '@/lib/truthcoin';
import {
  type CreateForm,
  canAddDecision,
  canCreate,
  dimensionsJson,
  draftError,
  draftOutcomeCount,
  isBlank,
  isStepAligned,
  listingFeeSats,
  marketOutcomeCount,
  type NewDecisionDraft,
  newDraft,
  outcomeError,
  parseInitialLiquidity,
  parseOpenPeriods,
  periodLabel,
  previewMeta,
  subsidySats,
  toDimension,
} from '@/lib/truthcoin-create';

const draft = (change: Partial<NewDecisionDraft> = {}): NewDecisionDraft => ({ ...newDraft(0, 5), ...change });

const periods = parseOpenPeriods(
  JSON.stringify([
    { period_index: 5, cheapest_available_slot_sats: 1000, cheapest_available_tier: 1, slots_available_by_tier: [0, 3, 4, 4, 4] },
    { period_index: 6, cheapest_available_slot_sats: 500, cheapest_available_tier: 0, slots_available_by_tier: [2, 4, 4, 4, 4] },
  ]),
);

describe('open periods', () => {
  it('reads the price and the slots of the cheapest tier', () => {
    expect(periods[0]).toEqual({ periodIndex: 5, cheapestSats: 1000, cheapestTier: 1, slotsByTier: [0, 3, 4, 4, 4] });
    expect(periodLabel(periods[0])).toBe('Period 5 · 1000 sats · 3 slots');
  });
});

describe('draftError', () => {
  it('needs a period and a header', () => {
    expect(draftError(draft({ periodIndex: null, header: 'Q' }))).toBe('Pick a period.');
    expect(draftError(draft())).toBe('Write a header.');
    expect(draftError(draft({ header: 'Q' }))).toBeNull();
  });

  it('checks a scaled range', () => {
    const scaled = (min: string, max: string, increment: string) => draftError(draft({ header: 'Q', type: 'scaled', min, max, increment }));
    expect(scaled('a', '1', '1')).toBe('Min, max and increment must be numbers.');
    expect(scaled('0', '', '1')).toBe('Min, max and increment must be numbers.');
    expect(scaled('5', '5', '1')).toBe('Max must be more than min.');
    expect(scaled('0', '10', '0')).toBe('The increment must be more than 0.');
    expect(scaled('0', '10', '3')).toBe('Max minus min must be a whole number of increments.');
    expect(scaled('0', '1', '0.1')).toBeNull();
  });

  it('needs 2 category labels', () => {
    expect(draftError(draft({ header: 'Q', type: 'category', optionLabels: ['Red', ' '] }))).toBe('Write 2 or more option labels.');
    expect(draftError(draft({ header: 'Q', type: 'category', optionLabels: ['Red', 'Green'] }))).toBeNull();
  });
});

describe('isStepAligned', () => {
  it('takes float noise and refuses a real gap', () => {
    expect(isStepAligned(0.3, 0.1)).toBe(true);
    expect(isStepAligned(1, 0.3)).toBe(false);
  });
});

describe('isBlank', () => {
  it('counts only the fields of the picked type', () => {
    expect(isBlank(draft())).toBe(true);
    expect(isBlank(draft({ type: 'scaled', option0Label: 'x' }))).toBe(true);
    expect(isBlank(draft({ type: 'scaled', max: '10' }))).toBe(false);
    expect(isBlank(draft({ type: 'category', optionLabels: ['a', ''] }))).toBe(false);
  });
});

describe('toDimension', () => {
  it('writes each type as market_create takes it', () => {
    expect(toDimension(draft({ header: ' Q ', option1Label: 'Rain' }))).toEqual({
      type: 'new',
      period_index: 5,
      decision_type: 'binary',
      header: 'Q',
      option_1_label: 'Rain',
    });
    expect(toDimension(draft({ header: 'Q', type: 'scaled', min: '0', max: '100', increment: '5' }))).toEqual({
      type: 'new',
      period_index: 5,
      decision_type: 'scaled',
      header: 'Q',
      min: 0,
      max: 100,
      increment: 5,
    });
    expect(toDimension(draft({ header: 'Q', type: 'category', optionLabels: ['Red', ' Green ', 'Blue'] }))).toEqual({
      type: 'new',
      period_index: 5,
      decision_type: 'category',
      header: 'Q',
      option_labels: ['Red', 'Green', 'Blue'],
    });
  });

  it('puts existing decisions first and skips blank cards', () => {
    expect(JSON.parse(dimensionsJson(['00aa'], [draft(), draft({ header: 'Q' })]))).toEqual([
      { type: 'existing', id: '00aa' },
      { type: 'new', period_index: 5, decision_type: 'binary', header: 'Q' },
    ]);
  });
});

describe('market totals', () => {
  const slots = parseSlots(
    JSON.stringify([
      { decision_id_hex: '00aa', period_index: 4, state: 'Claimed', decision: { header: 'Color?', decision_type: { Category: { options: ['R', 'G', 'B'] } } } },
    ]),
  );

  it('multiplies the outcomes of each dimension', () => {
    expect(draftOutcomeCount(draft({ type: 'category', optionLabels: ['a', 'b', 'c', 'd'] }))).toBe(4);
    expect(marketOutcomeCount(['00aa'], slots, [draft({ header: 'Q' })])).toBe(6);
    expect(marketOutcomeCount([], slots, [draft()])).toBe(1);
  });

  it('caps the outcomes at 256', () => {
    expect(outcomeError(256)).toBeNull();
    expect(outcomeError(512)).toBe('A market holds at most 256 outcomes. This one has 512.');
    expect(canAddDecision(128)).toBe(true);
    expect(canAddDecision(129)).toBe(false);
  });

  it('adds the cheapest claim price of each new decision', () => {
    expect(listingFeeSats([draft({ header: 'A' }), draft({ header: 'B', periodIndex: 6 }), draft()], periods)).toBe(1500);
  });
});

describe('canCreate', () => {
  const base: CreateForm = {
    title: 'Rain?',
    description: 'Rain at noon.',
    existingIds: [],
    drafts: [draft({ header: 'Q' })],
    method: 'initial',
    liquidity: '100000',
    beta: '7.0',
    tradingFee: '0.5',
    preview: null,
  };
  const liquidity = parseInitialLiquidity(JSON.stringify({ beta: 7, num_outcomes: 2, initial_liquidity_sats: 4852, min_treasury_sats: 4852 }));

  it('takes a full form', () => {
    expect(canCreate(base)).toBe(true);
    expect(subsidySats(base)).toBe(100000);
    expect(previewMeta(base)).toBe('1 decision · fee 0.5%');
  });

  it('refuses a missing part', () => {
    expect(canCreate({ ...base, title: ' ' })).toBe(false);
    expect(canCreate({ ...base, description: '' })).toBe(false);
    expect(canCreate({ ...base, drafts: [draft()] })).toBe(false);
    expect(canCreate({ ...base, drafts: [draft({ header: 'Q', type: 'scaled', max: '0' })] })).toBe(false);
    expect(canCreate({ ...base, liquidity: '0' })).toBe(false);
    expect(canCreate({ ...base, tradingFee: '0' })).toBe(false);
  });

  it('needs the calculated cost in beta mode', () => {
    expect(canCreate({ ...base, method: 'beta' })).toBe(false);
    expect(subsidySats({ ...base, method: 'beta' })).toBeNull();
    expect(canCreate({ ...base, method: 'beta', preview: liquidity })).toBe(true);
    expect(canCreate({ ...base, method: 'beta', beta: '0', preview: liquidity })).toBe(false);
    expect(subsidySats({ ...base, method: 'beta', preview: liquidity })).toBe(4852);
  });
});
