/** The avatar gradient of a wallet, as gradient_json stores it. */
export interface WalletGradient {
  colors: string[];
  stops: number[];
  center_x: number;
  center_y: number;
  radius: number;
  seed: number;
}

const gradientSchemes: readonly (readonly [string, string, string])[] = [
  ['#FF6B35', '#FF8C42', '#1A1A1A'],
  ['#2E7D32', '#4CAF50', '#0D1F0D'],
  ['#1976D2', '#42A5F5', '#0A1929'],
  ['#C2185B', '#E91E63', '#1A0A12'],
  ['#F57C00', '#FFA726', '#1F1209'],
  ['#7B1FA2', '#AB47BC', '#1A0D1F'],
  ['#0097A7', '#26C6DA', '#0A1A1F'],
  ['#D32F2F', '#EF5350', '#1F0A0A'],
];

function hashText(text: string): number {
  let h = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) {
    h = Math.imul(h ^ text.charCodeAt(i), 0x01000193);
  }
  return h >>> 0;
}

function seededRandom(seed: number): () => number {
  let a = seed;
  return () => {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** The gradient that a wallet id always gives, in the ranges of the desktop app. */
export function walletGradientFromId(walletId: string): WalletGradient {
  const seed = hashText(walletId);
  const random = seededRandom(seed);
  return {
    colors: [...gradientSchemes[Math.floor(random() * gradientSchemes.length)]],
    stops: [0, 0.4, 1],
    center_x: -0.3 + random() * 0.6,
    center_y: -0.4 + random() * 0.8,
    radius: 0.9 + random() * 0.5,
    seed,
  };
}

function savedGradient(gradientJson: string): WalletGradient | null {
  let raw: unknown;
  try {
    raw = JSON.parse(gradientJson);
  } catch {
    return null;
  }
  const g = (raw ?? {}) as Partial<Record<keyof WalletGradient, unknown>>;
  if (!Array.isArray(g.colors) || g.colors.length === 0 || !g.colors.every((c) => typeof c === 'string')) {
    return null;
  }
  const num = (v: unknown, fallback: number) => (typeof v === 'number' ? v : fallback);
  return {
    colors: g.colors,
    stops: Array.isArray(g.stops) ? g.stops.filter((v): v is number => typeof v === 'number') : [],
    center_x: num(g.center_x, 0),
    center_y: num(g.center_y, 0),
    radius: num(g.radius, 1),
    seed: num(g.seed, 0),
  };
}

/** The CSS background of a wallet avatar of size px. A wallet with no valid saved gradient gets one from its id. */
export function walletAvatarBackground(gradientJson: string, walletId: string, size: number): string {
  const g = savedGradient(gradientJson) ?? walletGradientFromId(walletId);
  const at = `${((g.center_x + 1) / 2) * 100}% ${((g.center_y + 1) / 2) * 100}%`;
  const parts = g.colors.map((c, i) => {
    const color = `#${c.replace('#', '')}`;
    return g.stops[i] === undefined ? color : `${color} ${g.stops[i] * 100}%`;
  });
  return `radial-gradient(circle ${g.radius * size}px at ${at}, ${parts.join(', ')})`;
}
