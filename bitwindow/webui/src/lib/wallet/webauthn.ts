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

export interface PasskeyResult {
  credentialId: Uint8Array<ArrayBuffer>;
  /** The credential as JSON for the server, with no PRF results. */
  credentialJson: string;
  /** The PRF output. The caller wipes it. Unset when the authenticator gave none at create. */
  prfSecret?: Uint8Array<ArrayBuffer>;
  prfEnabled: boolean;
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

async function call(run: () => Promise<Credential | null>): Promise<PublicKeyCredential> {
  let credential: Credential | null;
  try {
    credential = await run();
  } catch (err) {
    if (cancelled(err)) {
      throw new PasskeyCancelled();
    }
    throw err;
  }
  if (credential === null) {
    throw new PasskeyCancelled();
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

/** Signs in with a discoverable passkey from BeginLogin options. */
export async function getPasskey(passkeys: Passkeys, optionsJson: string): Promise<PasskeyResult & { prfSecret: Uint8Array<ArrayBuffer> }> {
  const publicKey = await requestOptions(optionsJson);
  const out = result(await call(() => passkeys.get({ publicKey })));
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
): Promise<Uint8Array<ArrayBuffer>> {
  const publicKey: PublicKeyCredentialRequestOptions = {
    rpId,
    challenge: crypto.getRandomValues(new Uint8Array(32)),
    allowCredentials: [{ type: 'public-key', id: new Uint8Array(credentialId) }],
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
