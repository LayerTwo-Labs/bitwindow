// @vitest-environment node
import { IDBFactory } from 'fake-indexeddb';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { fromBase64Url, toBase64Url, toHex } from '@/lib/wallet/bytes';
import {
  aad,
  DecryptError,
  deriveKek,
  importKey,
  indexedDbDeviceKeys,
  newDeviceKey,
  open,
  prfInput,
  randomKeyBytes,
  seal,
} from '@/lib/wallet/crypto';
import {
  createPasskey,
  credentialJson,
  getPasskey,
  NoPasskeyHere,
  noPromptMs,
  PasskeyCancelled,
  PasskeyUnavailable,
  type Passkeys,
  PrfUnsupported,
  passkeyPrf,
} from '@/lib/wallet/webauthn';
import { FakeAuthenticator } from './web-api-double';

const plain = new TextEncoder().encode('wallet view');

describe('wallet crypto', () => {
  it('uses the contract PRF input and AAD format', async () => {
    const expected = new Uint8Array(
      await crypto.subtle.digest('SHA-256', new TextEncoder().encode('bitwindow-web/prf/v1')),
    );
    expect(toHex(await prfInput())).toBe(toHex(expected));
    expect(new TextDecoder().decode(aad('wallets', 'id-1', 'view'))).toBe('bitwindow-web/v1|wallets|id-1|view');
  });

  it('opens what it seals, under the same KEK', async () => {
    const prf = crypto.getRandomValues(new Uint8Array(32));
    const sealed = await seal(await deriveKek(prf), plain, aad('wallets', 'a', 'view'));
    expect(sealed.length).toBe(12 + plain.length + 16);
    expect(await open(await deriveKek(prf), sealed, aad('wallets', 'a', 'view'), 'wallets')).toEqual(plain);
    const other = await deriveKek(crypto.getRandomValues(new Uint8Array(32)));
    await expect(open(other, sealed, aad('wallets', 'a', 'view'), 'wallets')).rejects.toThrow(DecryptError);
  });

  it('refuses a ciphertext under the AAD of another row, table or kind', async () => {
    const key = await importKey(randomKeyBytes());
    const sealed = await seal(key, plain, aad('wallets', 'a', 'view'));
    for (const wrong of [aad('wallets', 'b', 'view'), aad('user_data', 'a', 'view'), aad('wallets', 'a', 'seed')]) {
      await expect(open(key, sealed, wrong, 'wallets')).rejects.toThrow(DecryptError);
    }
    const tampered = sealed.slice();
    tampered[20] ^= 1;
    await expect(open(key, tampered, aad('wallets', 'a', 'view'), 'wallets')).rejects.toThrow(DecryptError);
  });

  it('wipes raw key bytes at import and keeps the key non-extractable', async () => {
    const raw = randomKeyBytes();
    const key = await importKey(raw);
    expect(raw.every((b) => b === 0)).toBe(true);
    expect(key.extractable).toBe(false);
  });

  it('keeps non-extractable device keys in IndexedDB', async () => {
    const store = indexedDbDeviceKeys('test', new IDBFactory());
    const key = await newDeviceKey();
    await store.put('account', key);
    const read = await store.get('account');
    expect(read?.extractable).toBe(false);
    const sealed = await seal(key, plain, aad('sessions', 'account', 'view_key'));
    expect(await open(read as CryptoKey, sealed, aad('sessions', 'account', 'view_key'), 'sessions')).toEqual(plain);
    await store.delete('account');
    expect(await store.get('account')).toBeUndefined();
  });

  it('reads and writes base64url', () => {
    const bytes = Uint8Array.from([251, 255, 0, 1]);
    expect(toBase64Url(bytes)).toBe('-_8AAQ');
    expect(fromBase64Url('-_8AAQ')).toEqual(bytes);
  });
});

describe('webauthn', () => {
  it('drops the PRF results from the credential JSON', async () => {
    const auth = new FakeAuthenticator();
    const credential = (await auth.create({
      publicKey: {
        rp: { name: 'x' },
        user: { id: new Uint8Array(4), name: 'u', displayName: 'u' },
        challenge: new Uint8Array(32),
        pubKeyCredParams: [],
        extensions: { prf: { eval: { first: await prfInput() } } },
      },
    })) as PublicKeyCredential;
    expect(credential.getClientExtensionResults().prf?.results).toBeDefined();
    const json = JSON.parse(credentialJson(credential));
    expect(json.clientExtensionResults).toEqual({ credProps: { rk: true } });
    expect(json.rawId).toBe(credential.id);
  });

  it('gives typed errors for no PRF and a closed prompt', async () => {
    const auth = new FakeAuthenticator();
    auth.credentials.push({
      id: new Uint8Array(16),
      secret: await crypto.subtle.generateKey({ name: 'HMAC', hash: 'SHA-256' }, false, ['sign']),
      userHandle: new Uint8Array(4),
    });
    expect((await passkeyPrf(auth, new Uint8Array(16), undefined)).length).toBe(32);
    auth.cancelNext = true;
    await expect(passkeyPrf(auth, new Uint8Array(16), undefined)).rejects.toThrow(PasskeyCancelled);
    auth.prfSupported = false;
    await expect(passkeyPrf(auth, new Uint8Array(16), undefined)).rejects.toThrow(PrfUnsupported);
  });

  describe('a refused call', () => {
    const refused: Passkeys = {
      create: () => Promise.reject(new DOMException('refused', 'NotAllowedError')),
      get: () => Promise.reject(new DOMException('refused', 'NotAllowedError')),
    };
    const challenge = toBase64Url(new Uint8Array(32));
    const createOptions = JSON.stringify({
      publicKey: { challenge, rp: { name: 'x' }, user: { id: toBase64Url(new Uint8Array(4)), name: 'u', displayName: 'u' } },
    });
    const getOptions = JSON.stringify({ publicKey: { challenge } });
    const calls = {
      create: () => createPasskey(refused, createOptions),
      prompt: () => getPasskey(refused, getOptions),
      otherDevice: () => getPasskey(refused, getOptions, 'otherDevice'),
      prf: () => passkeyPrf(refused, new Uint8Array(16), undefined),
      immediate: () => getPasskey(refused, getOptions, 'immediate'),
    };
    const slow = () => {
      let t = 0;
      vi.spyOn(performance, 'now').mockImplementation(() => {
        t += noPromptMs;
        return t;
      });
    };
    afterEach(() => vi.restoreAllMocks());

    it.each(['create', 'prompt', 'otherDevice', 'prf'] as const)('%s: gives PasskeyUnavailable when no prompt showed', async (name) => {
      await expect(calls[name]()).rejects.toThrow(PasskeyUnavailable);
    });

    it.each(['create', 'prompt', 'otherDevice', 'prf', 'immediate'] as const)('%s: gives PasskeyCancelled for a closed prompt', async (name) => {
      slow();
      await expect(calls[name]()).rejects.toThrow(PasskeyCancelled);
    });

    it('gives NoPasskeyHere for an immediate sign-in with no prompt', async () => {
      await expect(calls.immediate()).rejects.toThrow(NoPasskeyHere);
    });
  });
});
