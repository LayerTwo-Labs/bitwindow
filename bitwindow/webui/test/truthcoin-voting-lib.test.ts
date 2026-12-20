import { describe, expect, it } from 'vitest';
import { privateKeyProblem } from '@/components/truthcoin-import-key';
import { addressPubkeyHashHex, parsePeriod, parseSlots, parseVotes, revealWindowText, slotLabel, voteLabel } from '@/lib/truthcoin';

const period = JSON.stringify({
  period_id: 4,
  status: 'Closed',
  end_time: 120,
  stats: { total_voters: 3, active_voters: 2, participation_rate: 0.5 },
  decisions: [
    { decision_id_hex: 'd1', header: 'Rain?', decision_type: 'Binary' },
    { decision_id_hex: 'd2', header: 'Color?', decision_type: { Category: { options: ['Red', 'Green'] } } },
    { decision_id_hex: 'd3', header: 'Degrees?', decision_type: { Scaled: { min: 0, max: 40 } } },
  ],
  consensus: { outcomes: { d1: 1, d2: 1 } },
});

function base58(hex: string): string {
  const alphabet = '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';
  let value = BigInt(`0x${hex}`);
  let out = '';
  while (value > 0n) {
    out = alphabet[Number(value % 58n)] + out;
    value /= 58n;
  }
  return out;
}

describe('parsePeriod', () => {
  it('reads the decisions of each kind and the consensus', () => {
    const p = parsePeriod(period);
    expect(p?.decisions.map((d) => [d.id, d.kind, d.options])).toEqual([
      ['d1', 'binary', []],
      ['d2', 'category', ['Red', 'Green']],
      ['d3', 'scaled', []],
    ]);
    expect(p?.decisions[2].scaleMax).toBe(40);
    expect(p?.consensus?.get('d2')).toBe(1);
    expect(p?.consensus?.has('d3')).toBe(false);
  });

  it('has no consensus before the period resolves', () => {
    expect(parsePeriod(JSON.stringify({ period_id: 5, decisions: [] }))?.consensus).toBeNull();
  });
});

describe('voteLabel', () => {
  const [binary, category, scaled] = parsePeriod(period)?.decisions ?? [];
  it('names the answer of each kind', () => {
    expect(voteLabel(binary, 1)).toBe('Yes');
    expect(voteLabel(binary, 0)).toBe('No');
    expect(voteLabel(binary, 0.5)).toBe('0.5');
    expect(voteLabel(category, 1)).toBe('Green');
    expect(voteLabel(category, 2)).toBe('2');
    expect(voteLabel(scaled, 21)).toBe('21');
    expect(voteLabel(undefined, 3)).toBe('3');
  });
});

describe('parseSlots', () => {
  it('reads the claimed decision and its maker', () => {
    const slots = parseSlots(
      JSON.stringify([
        { decision_id_hex: 's1', period_index: 2, state: 'Ossified', decision: { header: 'Rain?', decision_type: 'Binary', market_maker_pubkey_hash: 'AB12' } },
        { decision_id_hex: 's2', period_index: 2 },
      ]),
    );
    expect(slots[0]).toMatchObject({ id: 's1', state: 'resolved', makerHash: 'ab12' });
    expect(slotLabel(slots[0])).toBe('Rain? (binary)');
    expect(slots[1]).toMatchObject({ state: 'available', decision: null });
  });
});

describe('parseVotes', () => {
  it('reads the decision, value and period', () => {
    expect(parseVotes(JSON.stringify([{ decision_id: 'd1', vote_value: 1, period_id: 4 }]))).toEqual([{ decisionId: 'd1', value: 1, periodId: 4 }]);
    expect(parseVotes('')).toEqual([]);
  });
});

describe('addressPubkeyHashHex', () => {
  it('decodes a base58 address into its 20-byte hash', () => {
    const hash = '0f1e2d3c4b5a69788796a5b4c3d2e1f00112233';
    expect(addressPubkeyHashHex(base58(hash))).toBe(`0${hash}`.slice(-40));
  });

  it('refuses text that is no base58', () => {
    expect(addressPubkeyHashHex('0OIl')).toBeNull();
  });
});

describe('revealWindowText', () => {
  it('counts blocks only on a test node', () => {
    expect(revealWindowText({ isTestingMode: true, blocksPerPeriod: 26, currentPeriod: 1 })).toBe('The reveal window lasts 2 blocks.');
    expect(revealWindowText({ isTestingMode: true, blocksPerPeriod: 10, currentPeriod: 1 })).toBe('The reveal window lasts 1 block.');
    expect(revealWindowText({ isTestingMode: false, blocksPerPeriod: 10, currentPeriod: 1 })).toBe('The reveal window is short.');
  });
});

describe('privateKeyProblem', () => {
  it('names what is wrong with the key', () => {
    expect(privateKeyProblem('')).toBeNull();
    expect(privateKeyProblem('zz')).toBe('A key holds only the characters 0-9 and a-f.');
    expect(privateKeyProblem('ab')).toBe('A key is 64 characters long. This one is 2.');
    expect(privateKeyProblem('a'.repeat(64))).toBeNull();
  });
});
