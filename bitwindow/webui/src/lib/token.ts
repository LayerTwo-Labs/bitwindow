const key = 'bitwindow.session';
const listeners = new Set<() => void>();

function changed(): void {
  for (const l of listeners) {
    l();
  }
}

export function readToken(): string | null {
  return window.sessionStorage.getItem(key);
}

export function storeToken(token: string): void {
  window.sessionStorage.setItem(key, token);
  changed();
}

export function clearToken(): void {
  window.sessionStorage.removeItem(key);
  changed();
}

export function subscribeToken(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

export function hasToken(): boolean {
  return readToken() !== null;
}
