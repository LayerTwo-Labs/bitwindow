/** The two web session tokens of one browser sign-in, and the bitwindowd origin they belong to. */
export type Session = { drivechaind: string; bitwindowd: string; bitwindowdUrl: string };

const key = 'bitwindow.session';
const listeners = new Set<() => void>();
let cachedText: string | null = null;
let cached: Session | null = null;

function changed(): void {
  for (const l of listeners) {
    l();
  }
}

export function readSession(): Session | null {
  const text = window.sessionStorage.getItem(key);
  if (text !== cachedText) {
    cachedText = text;
    cached = text === null ? null : (JSON.parse(text) as Session);
  }
  return cached;
}

export function storeSession(session: Session): void {
  window.sessionStorage.setItem(key, JSON.stringify(session));
  changed();
}

export function clearSession(): void {
  window.sessionStorage.removeItem(key);
  changed();
}

export function subscribeSession(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

export function hasSession(): boolean {
  return readSession() !== null;
}
