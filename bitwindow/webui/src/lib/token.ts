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
  const text = window.localStorage.getItem(key);
  if (text !== cachedText) {
    cachedText = text;
    cached = text === null ? null : (JSON.parse(text) as Session);
  }
  return cached;
}

export function storeSession(session: Session): void {
  window.localStorage.setItem(key, JSON.stringify(session));
  changed();
}

export function clearSession(): void {
  window.localStorage.removeItem(key);
  changed();
}

function onStorage(e: StorageEvent): void {
  if (e.key === key || e.key === null) {
    changed();
  }
}

/** Calls listener when the session changes, also from a sign-in or sign-out in another tab. */
export function subscribeSession(listener: () => void): () => void {
  if (listeners.size === 0) {
    window.addEventListener('storage', onStorage);
  }
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
    if (listeners.size === 0) {
      window.removeEventListener('storage', onStorage);
    }
  };
}

export function hasSession(): boolean {
  return readSession() !== null;
}
