import { WrongPassword } from '@/lib/wallet/types';

export const pbkdf2Iterations = 600_000;

/** A secret sealed with a password: AES-256-GCM under a PBKDF2-SHA256 key. */
export type SealedSecret = {
  version: 1;
  iterations: number;
  salt: Uint8Array<ArrayBuffer>;
  iv: Uint8Array<ArrayBuffer>;
  ciphertext: Uint8Array<ArrayBuffer>;
};

async function passwordKey(password: string, salt: Uint8Array<ArrayBuffer>, iterations: number): Promise<CryptoKey> {
  const material = await crypto.subtle.importKey('raw', new TextEncoder().encode(password), 'PBKDF2', false, [
    'deriveKey',
  ]);
  return crypto.subtle.deriveKey(
    { name: 'PBKDF2', hash: 'SHA-256', salt, iterations },
    material,
    { name: 'AES-GCM', length: 256 },
    false,
    ['encrypt', 'decrypt'],
  );
}

export async function seal(secret: string, password: string, iterations = pbkdf2Iterations): Promise<SealedSecret> {
  if (password === '') {
    throw new Error('the password is empty');
  }
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const key = await passwordKey(password, salt, iterations);
  const ciphertext = new Uint8Array(
    await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, new TextEncoder().encode(secret)),
  );
  return { version: 1, iterations, salt, iv, ciphertext };
}

/** Opens a sealed secret. Throws WrongPassword when the password does not open it. */
export async function open(sealed: SealedSecret, password: string): Promise<string> {
  const key = await passwordKey(password, sealed.salt, sealed.iterations);
  let plain: ArrayBuffer;
  try {
    plain = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: sealed.iv }, key, sealed.ciphertext);
  } catch (err) {
    if (err instanceof Error && err.name === 'OperationError') {
      throw new WrongPassword();
    }
    throw err;
  }
  return new TextDecoder().decode(plain);
}
