import { coinInputText, parseCoin } from '@/lib/format';

const maxSats = 21_000_000n * 100_000_000n;

/** The longest request that the Receive QR code shows with modules a phone can read. */
export const maxRequestLength = 500;

export type RequestFields = { amount: string; label: string; message: string };

/** The BIP-0021 URI of a request. A request with no amount, label or message is the plain address. */
export function bip21Uri(address: string, amountSats: bigint | null, label: string, message: string): string {
  const params = [
    amountSats === null ? '' : `amount=${coinInputText(amountSats)}`,
    label ? `label=${encodeURIComponent(label)}` : '',
    message ? `message=${encodeURIComponent(message)}` : '',
  ].filter(Boolean);
  return params.length ? `bitcoin:${address}?${params.join('&')}` : address;
}

export type PaymentRequest = { request: string; amountError: string | null; requestError: string | null };

/** The request for address from the typed fields. With a bad field, the request is the plain address. */
export function paymentRequest(address: string, fields: RequestFields, symbol: string): PaymentRequest {
  const amountText = fields.amount.trim();
  const sats = amountText === '' ? null : (parseCoin(amountText) ?? 0n);
  let amountError: string | null = null;
  if (sats !== null && sats <= 0n) {
    amountError = 'Enter an amount above zero, or leave the field empty';
  } else if (sats !== null && sats > maxSats) {
    amountError = `The amount is more than 21 million ${symbol}`;
  }
  const uri = bip21Uri(address, sats, fields.label.trim(), fields.message.trim());
  const requestError =
    amountError === null && uri.length > maxRequestLength
      ? 'The label and the message are too long for a payment request'
      : null;
  const request = address === '' || amountError !== null || requestError !== null ? address : uri;
  return { request, amountError, requestError };
}

/** The fields of a BIP-0021 URI that a send fills. */
export type ParsedRequest = { address: string; amountSats: bigint | null; label: string };

/** True when text starts with the bitcoin: scheme. */
export function hasBitcoinScheme(text: string): boolean {
  return text.trimStart().toLowerCase().startsWith('bitcoin:');
}

function decode(text: string): string {
  try {
    return decodeURIComponent(text);
  } catch {
    throw new Error('Invalid percent encoding');
  }
}

/** Parses a BIP-0021 URI. Throws an error that says what is wrong. */
export function parseBitcoinUri(text: string): ParsedRequest {
  let uri = text.trim();
  if (!hasBitcoinScheme(uri)) {
    throw new Error('Not a bitcoin URI');
  }
  if (uri.startsWith('//', 8)) {
    uri = uri.slice(0, 8) + uri.slice(10);
  }
  const queryStart = uri.indexOf('?', 8);
  const address = uri.slice(8, queryStart === -1 ? undefined : queryStart);
  if (address === '') {
    throw new Error('No address specified');
  }
  if (!/^[A-Za-z0-9]+$/.test(address)) {
    throw new Error('Invalid address');
  }
  const params = new Map<string, string>();
  if (queryStart !== -1) {
    for (const param of uri.slice(queryStart + 1).split('&')) {
      const separator = param.indexOf('=');
      if (separator === -1) {
        continue;
      }
      const key = decode(param.slice(0, separator));
      if (key.startsWith('req-')) {
        throw new Error(`Required parameter not understood: ${key}`);
      }
      params.set(key, decode(param.slice(separator + 1)));
    }
  }
  const amount = params.get('amount');
  let amountSats: bigint | null = null;
  if (amount !== undefined) {
    if (!/^\d+(\.\d{0,8})?$|^\.\d{1,8}$/.test(amount)) {
      throw new Error('Invalid amount format');
    }
    amountSats = parseCoin(amount);
  }
  return { address, amountSats, label: params.get('label') ?? '' };
}
