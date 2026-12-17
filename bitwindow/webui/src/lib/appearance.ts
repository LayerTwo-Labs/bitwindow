export type ThemeMode = 'system' | 'light' | 'dark';
export type FontChoice = 'sans' | 'mono';
export type Appearance = { theme: ThemeMode; font: FontChoice };

export const appearanceKey = 'bitwindow.appearance';
const defaults: Appearance = { theme: 'system', font: 'sans' };
const listeners = new Set<() => void>();
let cachedText: string | null = null;
let cached: Appearance = defaults;

/** The mode after one press of the theme button, in the order of the app. */
export function nextTheme(mode: ThemeMode): ThemeMode {
  if (mode === 'dark') {
    return 'light';
  }
  return mode === 'light' ? 'system' : 'dark';
}

export function parseAppearance(text: string | null): Appearance {
  if (text === null) {
    return defaults;
  }
  let raw: unknown;
  try {
    raw = JSON.parse(text);
  } catch {
    return defaults;
  }
  const value = (raw ?? {}) as Partial<Record<keyof Appearance, unknown>>;
  return {
    theme: value.theme === 'light' || value.theme === 'dark' ? value.theme : 'system',
    font: value.font === 'mono' ? 'mono' : 'sans',
  };
}

export function readAppearance(): Appearance {
  const text = window.localStorage.getItem(appearanceKey);
  if (text !== cachedText) {
    cachedText = text;
    cached = parseAppearance(text);
  }
  return cached;
}

export function applyAppearance(value: Appearance): void {
  const root = document.documentElement;
  root.dataset.theme = value.theme;
  root.dataset.font = value.font;
}

export function storeAppearance(value: Appearance): void {
  window.localStorage.setItem(appearanceKey, JSON.stringify(value));
  applyAppearance(value);
  for (const l of listeners) {
    l();
  }
}

export function subscribeAppearance(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

export const defaultAppearance = defaults;

/** Sets the saved theme and font before the first paint. */
export const appearanceBootScript = `try{var a=JSON.parse(localStorage.getItem(${JSON.stringify(appearanceKey)})||'{}');var r=document.documentElement;r.dataset.theme=a.theme==='light'||a.theme==='dark'?a.theme:'system';r.dataset.font=a.font==='mono'?'mono':'sans'}catch(e){}`;
