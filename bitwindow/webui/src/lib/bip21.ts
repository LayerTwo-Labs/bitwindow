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
