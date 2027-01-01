import { fromBase64Url, toBase64Url } from '@/lib/wallet/bytes';
import { prfInput } from '@/lib/wallet/crypto';

/** The two calls of navigator.credentials that the vault makes. */
export type Passkeys = Pick<CredentialsContainer, 'create' | 'get'>;

/** The browser or the passkey provider has no WebAuthn PRF. */
export class PrfUnsupported extends Error {
  constructor() {
    super('this browser or passkey provider does not support the passkey PRF extension');
    this.name = 'PrfUnsupported';
  }
}

/** The user closed the passkey prompt, or it timed out. */
export class PasskeyCancelled extends Error {
  constructor() {
    super('the passkey prompt was closed');
    this.name = 'PasskeyCancelled';
  }
}

/** The browser refused the passkey call and showed no prompt, as an in-app browser does. */
export class PasskeyUnavailable extends Error {
  constructor() {
    super('this browser showed no passkey prompt');
    this.name = 'PasskeyUnavailable';
  }
}

/** An immediate sign-in found no passkey of this site on the device. */
export class NoPasskeyHere extends Error {
  constructor() {
    super('this device has no passkey for BitWindow');
    this.name = 'NoPasskeyHere';
  }
}

/** The browser reports immediate mediation, but its credentials.get refuses it. */
export class ImmediateUnsupported extends Error {
  constructor() {
    super('this browser does not support immediate passkey sign-in');
    this.name = 'ImmediateUnsupported';
  }
}

/** How a sign-in asks for a passkey. */
export type SignInMode =
  /** The browser shows its passkey prompt. */
  | 'prompt'
  /** The browser shows a prompt only when the device holds a passkey of this site. Otherwise it fails with NoPasskeyHere. */
  | 'immediate'
  /** The browser prefers a passkey on another device, such as a phone. */
  | 'otherDevice';

/** True when the browser supports immediate mediation for a sign-in. */
export async function immediateSignInSupported(): Promise<boolean> {
  if (typeof PublicKeyCredential === 'undefined') {
    return false;
  }
  const withCapabilities = PublicKeyCredential as unknown as { getClientCapabilities?: () => Promise<Record<string, boolean>> };
  if (withCapabilities.getClientCapabilities === undefined) {
    return false;
  }
  const capabilities = await withCapabilities.getClientCapabilities();
  return capabilities.immediateGet === true;
}

export interface PasskeyResult {
  credentialId: Uint8Array<ArrayBuffer>;
  /** The credential as JSON for the server, with no PRF results. */
  credentialJson: string;
  /** The PRF output. The caller wipes it. Unset when the authenticator gave none at create. */
  prfSecret?: Uint8Array<ArrayBuffer>;
  prfEnabled: boolean;
  /** How the browser reaches the authenticator, as create gave it. */
  transports?: AuthenticatorTransport[];
}

type JsonObject = Record<string, unknown>;
type JsonDescriptor = { id: string; type: PublicKeyCredentialType; transports?: AuthenticatorTransport[] };

function publicKeyOptions(optionsJson: string): JsonObject {
  const parsed = JSON.parse(optionsJson) as JsonObject;
  return (parsed.publicKey ?? parsed) as JsonObject;
}

function descriptors(list: unknown): PublicKeyCredentialDescriptor[] | undefined {
  return (list as JsonDescriptor[] | undefined)?.map((d) => ({ ...d, id: fromBase64Url(d.id) }));
}

async function prfExtension(extensions: unknown): Promise<AuthenticationExtensionsClientInputs> {
  return { ...(extensions as AuthenticationExtensionsClientInputs), prf: { eval: { first: await prfInput() } } };
}

/** PublicKeyCredentialCreationOptions from the server JSON, with the PRF eval input. */
export async function creationOptions(optionsJson: string): Promise<PublicKeyCredentialCreationOptions> {
  const o = publicKeyOptions(optionsJson);
  const user = o.user as { id: string; name: string; displayName: string };
  return {
    ...(o as unknown as PublicKeyCredentialCreationOptions),
    challenge: fromBase64Url(o.challenge as string),
    user: { ...user, id: fromBase64Url(user.id) },
    excludeCredentials: descriptors(o.excludeCredentials),
    extensions: await prfExtension(o.extensions),
  };
}

/** PublicKeyCredentialRequestOptions from the server JSON, with the PRF eval input. */
export async function requestOptions(optionsJson: string): Promise<PublicKeyCredentialRequestOptions> {
  const o = publicKeyOptions(optionsJson);
  return {
    ...(o as unknown as PublicKeyCredentialRequestOptions),
    challenge: fromBase64Url(o.challenge as string),
    allowCredentials: descriptors(o.allowCredentials),
    extensions: await prfExtension(o.extensions),
  };
}

function b64(buffer: ArrayBuffer | ArrayBufferView | null | undefined): string | undefined {
  if (buffer === null || buffer === undefined) {
    return undefined;
  }
  return toBase64Url(
    buffer instanceof ArrayBuffer ? new Uint8Array(buffer) : new Uint8Array(buffer.buffer, buffer.byteOffset, buffer.byteLength),
  );
}

/** Copies the PRF output and wipes the copy the browser returned. */
function takePrfSecret(results: AuthenticationExtensionsClientOutputs): Uint8Array<ArrayBuffer> | undefined {
  const first = results.prf?.results?.first;
  if (first === undefined) {
    return undefined;
  }
  const view =
    first instanceof ArrayBuffer ? new Uint8Array(first) : new Uint8Array(first.buffer, first.byteOffset, first.byteLength);
  const secret = new Uint8Array(view);
  view.fill(0);
  return secret;
}

/** The credential JSON for the server. It never holds `clientExtensionResults.prf`. */
export function credentialJson(credential: PublicKeyCredential): string {
  const response = credential.response as AuthenticatorAttestationResponse & AuthenticatorAssertionResponse;
  const { prf: _prf, ...extensions } = credential.getClientExtensionResults();
  return JSON.stringify({
    id: credential.id,
    rawId: b64(credential.rawId),
    type: credential.type,
    authenticatorAttachment: credential.authenticatorAttachment ?? undefined,
    response: {
      clientDataJSON: b64(response.clientDataJSON),
      attestationObject: b64(response.attestationObject),
      transports: response.getTransports?.(),
      authenticatorData: b64(response.authenticatorData),
      signature: b64(response.signature),
      userHandle: b64(response.userHandle),
    },
    clientExtensionResults: extensions,
  });
}

function cancelled(err: unknown): boolean {
  return err instanceof DOMException && (err.name === 'NotAllowedError' || err.name === 'AbortError');
}

/** A NotAllowedError faster than this showed no prompt, because a person cannot see a prompt and close it this fast. A slower one is a closed prompt. */
export const noPromptMs = 1000;

/** True for an iOS in-app browser. Safari reports the fixed build 15E148, and an in-app view reports the real build. */
export function iosInAppBrowser(userAgent: string, standalone: boolean): boolean {
  if (standalone || !/\b(iPhone|iPad|iPod)\b/.test(userAgent) || !/ Safari\//.test(userAgent)) {
    return false;
  }
  const build = /\bMobile\/(\w+)/.exec(userAgent)?.[1];
  return build !== undefined && build !== '15E148';
}

function inAppBrowser(): boolean {
  if (typeof navigator === 'undefined') {
    return false;
  }
  return iosInAppBrowser(navigator.userAgent, (navigator as { standalone?: boolean }).standalone === true);
}

async function call(run: () => Promise<Credential | null>, immediate = false): Promise<PublicKeyCredential> {
  if (inAppBrowser()) {
    throw new PasskeyUnavailable();
  }
  let credential: Credential | null;
  const started = performance.now();
  try {
    credential = await run();
  } catch (err) {
    if (immediate && err instanceof TypeError) {
      throw new ImmediateUnsupported();
    }
    if (err instanceof DOMException && err.name === 'NotAllowedError' && performance.now() - started < noPromptMs) {
      throw immediate ? new NoPasskeyHere() : new PasskeyUnavailable();
    }
    if (cancelled(err)) {
      throw new PasskeyCancelled();
    }
    throw err;
  }
  if (credential === null) {
    throw immediate ? new NoPasskeyHere() : new PasskeyCancelled();
  }
  return credential as PublicKeyCredential;
}

function result(credential: PublicKeyCredential): PasskeyResult {
  const extensions = credential.getClientExtensionResults();
  const prfSecret = takePrfSecret(extensions);
  return {
    credentialId: new Uint8Array(credential.rawId),
    credentialJson: credentialJson(credential),
    prfSecret,
    prfEnabled: extensions.prf?.enabled === true || prfSecret !== undefined,
    transports: (credential.response as AuthenticatorAttestationResponse).getTransports?.() as AuthenticatorTransport[] | undefined,
  };
}

/** Makes a passkey from BeginRegistration options. Throws PrfUnsupported if the passkey has no PRF. */
export async function createPasskey(passkeys: Passkeys, optionsJson: string): Promise<PasskeyResult> {
  const publicKey = await creationOptions(optionsJson);
  const out = result(await call(() => passkeys.create({ publicKey })));
  if (!out.prfEnabled) {
    throw new PrfUnsupported();
  }
  return out;
}

/** The request of navigator.credentials.get for a sign-in mode. */
export function signInRequest(publicKey: PublicKeyCredentialRequestOptions, mode: SignInMode): CredentialRequestOptions {
  switch (mode) {
    case 'prompt':
      return { publicKey };
    case 'immediate':
      return { publicKey, mediation: 'immediate' as CredentialMediationRequirement };
    case 'otherDevice':
      return { publicKey: { ...publicKey, allowCredentials: [], hints: ['hybrid'] } as PublicKeyCredentialRequestOptions };
  }
}

/** Signs in with a discoverable passkey from BeginLogin options. */
export async function getPasskey(
  passkeys: Passkeys,
  optionsJson: string,
  mode: SignInMode = 'prompt',
): Promise<PasskeyResult & { prfSecret: Uint8Array<ArrayBuffer> }> {
  const publicKey = await requestOptions(optionsJson);
  const out = result(await call(() => passkeys.get(signInRequest(publicKey, mode)), mode === 'immediate'));
  if (out.prfSecret === undefined) {
    throw new PrfUnsupported();
  }
  return { ...out, prfSecret: out.prfSecret };
}

/** Asks one passkey for its PRF output only. `rpId` unset means the page domain. The server sees nothing of it. The caller wipes the secret. */
export async function passkeyPrf(
  passkeys: Passkeys,
  credentialId: Uint8Array,
  rpId: string | undefined,
  transports?: AuthenticatorTransport[],
): Promise<Uint8Array<ArrayBuffer>> {
  const publicKey: PublicKeyCredentialRequestOptions = {
    rpId,
    challenge: crypto.getRandomValues(new Uint8Array(32)),
    allowCredentials: [{ type: 'public-key', id: new Uint8Array(credentialId), transports }],
    userVerification: 'required',
    extensions: await prfExtension(undefined),
  };
  const secret = takePrfSecret((await call(() => passkeys.get({ publicKey }))).getClientExtensionResults());
  if (secret === undefined) {
    throw new PrfUnsupported();
  }
  return secret;
}

/** The passkeys of this browser. Throws PrfUnsupported when the browser has no WebAuthn. */
export function browserPasskeys(): Passkeys {
  if (typeof navigator === 'undefined' || navigator.credentials === undefined || typeof PublicKeyCredential === 'undefined') {
    throw new PrfUnsupported();
  }
  return navigator.credentials;
}

/** Asks the password manager to remove the passkey `credentialId` of relying party `rpId`. */
export type RemovePasskey = (credentialId: Uint8Array, rpId: string) => Promise<void>;

/** The WebAuthn Signal API of this browser, or undefined when it has none. */
export function browserRemovePasskey(): RemovePasskey | undefined {
  if (typeof PublicKeyCredential === 'undefined') {
    return undefined;
  }
  const api = PublicKeyCredential as unknown as {
    signalUnknownCredential?: (options: { rpId: string; credentialId: string }) => Promise<void>;
  };
  const signal = api.signalUnknownCredential;
  if (signal === undefined) {
    return undefined;
  }
  return (credentialId, rpId) => signal.call(PublicKeyCredential, { rpId, credentialId: toBase64Url(credentialId) });
}
