import { fromBase64Url } from '@/lib/wallet/bytes';

/** The channel name of every BitWindow Connect message. */
export const channel = 'bitwindow-connect/1';

/** The error codes of BitWindow Connect. */
export const errorCode = {
  userRejected: 4001,
  unauthorized: 4100,
  unsupportedMethod: 4200,
  disconnected: 4900,
  chainUnsupported: 4901,
  requestOpen: -32600,
  invalidParams: -32602,
  internal: -32603,
  limitExceeded: -32005,
} as const;

export type ErrorCode = (typeof errorCode)[keyof typeof errorCode];

/** An error that the wallet sends to the site. Its message holds no key, address or balance. */
export class SiteError extends Error {
  constructor(
    readonly code: ErrorCode,
    message: string,
  ) {
    super(message);
    this.name = 'SiteError';
  }
}

/** The chains with site addresses and payments. A site can get access to any active chain. */
export const connectChains = ['l1', 'thunder', 'bitnames', 'truthcoin'] as const;

export type ConnectChain = (typeof connectChains)[number];

export type ConnectNetwork = 'ecash' | 'signet';

export type ConnectRequest =
  | { method: 'connect'; params: { chains: string[] } }
  | { method: 'getAddress'; params: { chain: ConnectChain } }
  | { method: 'sendTransfer'; params: { chain: ConnectChain; to: string; amountSats: bigint } }
  | { method: 'signIn'; params: { statement: string; nonce: string } }
  | { method: 'signAddressMessage'; params: { chain: 'l1'; address: string; message: string } }
  | { method: 'getSolanaAccount'; params: Record<string, never> }
  | { method: 'signSolanaTransaction'; params: { transaction: Uint8Array } }
  | { method: 'signAndSendSolanaTransaction'; params: { transaction: Uint8Array } }
  | { method: 'signSolanaMessage'; params: { message: string } };

export type ConnectMethod = ConnectRequest['method'];

export type SiteMessage = { kind: 'hello' } | { kind: 'request'; id: string; request: ConnectRequest } | { kind: 'badRequest'; id: string; error: SiteError };

const maxIdLength = 64;
const maxChainName = 255;
/** L1 and each of the 256 sidechain slots. */
const maxChains = 257;
const maxAddressLength = 200;
const maxStatementBytes = 256;
const maxMessageBytes = 1024;
const maxTransactionBytes = 1232;
const base64Format = /^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/;
const nonceFormat = /^[A-Za-z0-9]{8,64}$/;
const amountFormat = /^[1-9][0-9]{0,18}$/;
const maxAmountSats = (1n << 63n) - 1n;
// biome-ignore lint/suspicious/noControlCharactersInRegex: the rule is to find control characters.
const controlChars = /[\u0000-\u001f\u007f-\u009f]/;
// biome-ignore lint/suspicious/noControlCharactersInRegex: the rule is to find control characters.
const controlCharsButLineFeed = /[\u0000-\u0009\u000b-\u001f\u007f-\u009f]/;

const encoder = new TextEncoder();

function invalid(message: string): SiteError {
  return new SiteError(errorCode.invalidParams, message);
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  if (typeof value !== 'object' || value === null || Array.isArray(value)) {
    return false;
  }
  const proto = Object.getPrototypeOf(value);
  return proto === Object.prototype || proto === null;
}

/** The fields of params, which must hold exactly `keys`. */
function fields(params: unknown, keys: readonly string[]): Record<string, unknown> {
  if (!isPlainObject(params)) {
    throw invalid('params must be an object');
  }
  const got = Object.keys(params);
  for (const key of got) {
    if (!keys.includes(key)) {
      throw invalid(`params has the unknown field "${key}"`);
    }
  }
  for (const key of keys) {
    if (!got.includes(key)) {
      throw invalid(`params has no field "${key}"`);
    }
  }
  return params;
}

function text(value: unknown, name: string): string {
  if (typeof value !== 'string') {
    throw invalid(`${name} must be a string`);
  }
  return value;
}

/** A chain with payments. An unknown name gives 4901. */
export function parseChain(value: unknown): ConnectChain {
  const name = text(value, 'chain');
  const chain = connectChains.find((c) => c === name);
  if (chain === undefined) {
    throw new SiteError(errorCode.chainUnsupported, 'the wallet does not support this chain');
  }
  return chain;
}

/** Whole sats: decimal, no sign, no leading zero, more than zero. */
export function parseAmount(value: unknown): bigint {
  const digits = text(value, 'amount');
  if (!amountFormat.test(digits)) {
    throw invalid('amount must be whole sats in decimal, with no sign and no leading zero');
  }
  const sats = BigInt(digits);
  if (sats > maxAmountSats) {
    throw invalid('amount is too large');
  }
  return sats;
}

function parseChainList(value: unknown): string[] {
  if (!Array.isArray(value) || value.length === 0 || value.length > maxChains) {
    throw invalid('chains must be a list of chain names');
  }
  return value.map((c) => {
    if (typeof c !== 'string' || c.length === 0 || c.length > maxChainName) {
      throw invalid('chains must be a list of chain names');
    }
    return c;
  });
}

function parseStatement(value: unknown): string {
  const statement = text(value, 'statement');
  if (encoder.encode(statement).length > maxStatementBytes || controlChars.test(statement)) {
    throw invalid('statement must be at most 256 bytes with no control characters');
  }
  return statement;
}

function parseNonce(value: unknown): string {
  const nonce = text(value, 'nonce');
  if (!nonceFormat.test(nonce)) {
    throw invalid('nonce must be 8 to 64 letters and digits');
  }
  return nonce;
}

function parseAddress(value: unknown, name: string): string {
  const address = text(value, name);
  if (address.length === 0 || address.length > maxAddressLength || controlChars.test(address) || address.trim() !== address) {
    throw invalid(`${name} is not an address`);
  }
  return address;
}

function parseMessageText(value: unknown): string {
  const message = text(value, 'message');
  const bytes = encoder.encode(message).length;
  if (bytes === 0 || bytes > maxMessageBytes || controlCharsButLineFeed.test(message)) {
    throw invalid('message must be 1 to 1024 bytes with no control characters except the line feed');
  }
  return message;
}

function parseBase64(value: unknown, name: string, maxBytes: number): Uint8Array {
  const encoded = text(value, name);
  const bytes = encoded.length > 0 && encoded.length <= Math.ceil(maxBytes / 3) * 4 && base64Format.test(encoded) ? fromBase64Url(encoded) : undefined;
  if (bytes === undefined || bytes.length > maxBytes) {
    throw invalid(`${name} must be base64 of 1 to ${maxBytes} bytes`);
  }
  return bytes;
}

const utf8 = new TextDecoder('utf-8', { fatal: true });

function parseSolanaMessage(value: unknown): string {
  const bytes = parseBase64(value, 'message', maxMessageBytes);
  let message: string;
  try {
    message = utf8.decode(bytes);
  } catch {
    throw invalid('message must be UTF-8 text');
  }
  return parseMessageText(message);
}

/** The typed request of `method` and `params`. */
export function parseRequest(method: unknown, params: unknown): ConnectRequest {
  switch (method) {
    case 'connect':
      return { method, params: { chains: parseChainList(fields(params, ['chains']).chains) } };
    case 'getAddress':
      return { method, params: { chain: parseChain(fields(params, ['chain']).chain) } };
    case 'sendTransfer': {
      const p = fields(params, ['chain', 'to', 'amount']);
      return {
        method,
        params: { chain: parseChain(p.chain), to: parseAddress(p.to, 'to'), amountSats: parseAmount(p.amount) },
      };
    }
    case 'signIn': {
      const p = fields(params, ['statement', 'nonce']);
      return { method, params: { statement: parseStatement(p.statement), nonce: parseNonce(p.nonce) } };
    }
    case 'signAddressMessage': {
      const p = fields(params, ['chain', 'address', 'message']);
      const chain = parseChain(p.chain);
      if (chain !== 'l1') {
        throw new SiteError(errorCode.chainUnsupported, 'address proofs support l1 only');
      }
      return {
        method,
        params: { chain, address: parseAddress(p.address, 'address'), message: parseMessageText(p.message) },
      };
    }
    case 'getSolanaAccount':
      fields(params, []);
      return { method, params: {} };
    case 'signSolanaTransaction':
    case 'signAndSendSolanaTransaction':
      return { method, params: { transaction: parseBase64(fields(params, ['transaction']).transaction, 'transaction', maxTransactionBytes) } };
    case 'signSolanaMessage':
      return { method, params: { message: parseSolanaMessage(fields(params, ['message']).message) } };
    default:
      throw new SiteError(errorCode.unsupportedMethod, 'the wallet does not know this method');
  }
}

/** A message from the site, or undefined for one of another channel or shape. */
export function parseSiteMessage(data: unknown): SiteMessage | undefined {
  if (!isPlainObject(data) || data.channel !== channel) {
    return undefined;
  }
  if (data.type === 'hello') {
    return { kind: 'hello' };
  }
  if (data.type !== 'request' || typeof data.id !== 'string' || data.id.length === 0 || data.id.length > maxIdLength) {
    return undefined;
  }
  try {
    return { kind: 'request', id: data.id, request: parseRequest(data.method, data.params) };
  } catch (err) {
    if (err instanceof SiteError) {
      return { kind: 'badRequest', id: data.id, error: err };
    }
    throw err;
  }
}

/** The origin of a site that may connect: https, or http on localhost. Undefined for any other. */
export function siteOrigin(origin: string): string | undefined {
  let url: URL;
  try {
    url = new URL(origin);
  } catch {
    return undefined;
  }
  if (url.origin !== origin) {
    return undefined;
  }
  if (url.protocol === 'https:' || (url.protocol === 'http:' && url.hostname === 'localhost')) {
    return origin;
  }
  return undefined;
}

/** RFC 3339 in UTC, to the second. */
function rfc3339(date: Date): string {
  return date.toISOString().replace(/\.\d{3}Z$/, 'Z');
}

/** How long a sign-in text stays valid. */
export const signInLifetimeMs = 10 * 60 * 1000;

/** The sign-in text of EIP-4361 layout that the wallet signs. */
export function signInText(input: {
  origin: string;
  identityKey: string;
  statement: string;
  network: ConnectNetwork;
  nonce: string;
  issuedAt: Date;
}): string {
  const { host } = new URL(input.origin);
  return [
    `${host} wants you to sign in with your BitWindow key:`,
    input.identityKey,
    '',
    input.statement,
    '',
    `URI: ${input.origin}`,
    'Version: 1',
    `Network: ${input.network}`,
    `Nonce: ${input.nonce}`,
    `Issued At: ${rfc3339(input.issuedAt)}`,
    `Expiration Time: ${rfc3339(new Date(input.issuedAt.getTime() + signInLifetimeMs))}`,
  ].join('\n');
}

export type ConnectResult =
  | { network: ConnectNetwork; chains: string[]; identityKey: string }
  | { address: string }
  | { txid: string }
  | { text: string; signature: string }
  | { signature: string }
  | { transaction: string };

export type WalletMessage =
  | { channel: typeof channel; type: 'ready' }
  | { channel: typeof channel; type: 'response'; id: string; result: ConnectResult }
  | { channel: typeof channel; type: 'response'; id: string; error: { code: ErrorCode; message: string } }
  | { channel: typeof channel; type: 'event'; name: 'grantChanged'; data: { chains: string[] } | null }
  | { channel: typeof channel; type: 'event'; name: 'walletChanged'; data: null };
