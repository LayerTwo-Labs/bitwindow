import { describe, expect, it } from 'vitest';
import { bip21Uri, hasBitcoinScheme, maxRequestLength, parseBitcoinUri, paymentRequest } from '@/lib/bip21';

const address = 'bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080';
const fields = (amount = '', label = '', message = '') => ({ amount, label, message });

describe('bip21Uri', () => {
  it('gives the plain address with no amount, label or message', () => {
    expect(bip21Uri(address, null, '', '')).toBe(address);
  });

  it('writes the amount in whole coins with no trailing zeros', () => {
    expect(bip21Uri(address, 150_000_000n, '', '')).toBe(`bitcoin:${address}?amount=1.5`);
    expect(bip21Uri(address, 100_000_000n, '', '')).toBe(`bitcoin:${address}?amount=1`);
    expect(bip21Uri(address, 1n, '', '')).toBe(`bitcoin:${address}?amount=0.00000001`);
    expect(bip21Uri(address, 2_100_000_000_000_000n, '', '')).toBe(`bitcoin:${address}?amount=21000000`);
  });

  it('percent-encodes the label and the message as Flutter does', () => {
    expect(bip21Uri(address, 12_345n, 'Rent & bills', 'Pay 50% now?')).toBe(
      `bitcoin:${address}?amount=0.00012345&label=Rent%20%26%20bills&message=Pay%2050%25%20now%3F`,
    );
    expect(bip21Uri(address, null, 'Åse=#1', '')).toBe(`bitcoin:${address}?label=%C3%85se%3D%231`);
    expect(bip21Uri(address, null, '', "a-b_c.d!e~f*g'h(i)")).toBe(`bitcoin:${address}?message=a-b_c.d!e~f*g'h(i)`);
    expect(bip21Uri(address, null, '🙂', '')).toBe(`bitcoin:${address}?label=%F0%9F%99%82`);
  });
});

describe('paymentRequest', () => {
  it('trims the fields and builds the request', () => {
    expect(paymentRequest(address, fields(' 0.25 ', ' Rent ', ' Thanks '), 'BTC')).toEqual({
      request: `bitcoin:${address}?amount=0.25&label=Rent&message=Thanks`,
      amountError: null,
      requestError: null,
    });
  });

  it('reads an amount with group marks and a leading point', () => {
    expect(paymentRequest(address, fields('0.1000,0000'), 'BTC').request).toBe(`bitcoin:${address}?amount=0.1`);
    expect(paymentRequest(address, fields('.5'), 'BTC').request).toBe(`bitcoin:${address}?amount=0.5`);
    expect(paymentRequest(address, fields('1 000'), 'BTC').request).toBe(`bitcoin:${address}?amount=1000`);
  });

  it('refuses a zero, bad or too precise amount and shows the plain address', () => {
    for (const amount of ['0', '0.000', 'abc', '1.123456789', '.', '-1', '1e3']) {
      expect(paymentRequest(address, fields(amount, 'Rent'), 'BTC')).toEqual({
        request: address,
        amountError: 'Enter an amount above zero, or leave the field empty',
        requestError: null,
      });
    }
  });

  it('refuses more than 21 million coins with the ticker of the network', () => {
    expect(paymentRequest(address, fields('21000000'), 'BTC').amountError).toBeNull();
    expect(paymentRequest(address, fields('21000000.00000001'), 'ECX')).toEqual({
      request: address,
      amountError: 'The amount is more than 21 million ECX',
      requestError: null,
    });
  });

  it('refuses a request that does not fit in the QR code', () => {
    const fits = paymentRequest(address, fields('', 'x'.repeat(maxRequestLength - address.length - 15)), 'BTC');
    expect(fits.request.length).toBe(maxRequestLength);
    expect(fits.requestError).toBeNull();
    const long = paymentRequest(address, fields('', 'x'.repeat(maxRequestLength - address.length - 14)), 'BTC');
    expect(long).toEqual({
      request: address,
      amountError: null,
      requestError: 'The label and the message are too long for a payment request',
    });
  });

  it('counts the encoded length, not the typed length', () => {
    const typed = ' '.repeat(10) + '&'.repeat(160);
    expect(paymentRequest(address, fields('', typed), 'BTC').requestError).not.toBeNull();
  });

  it('gives an empty request with no address', () => {
    expect(paymentRequest('', fields('1', 'Rent'), 'BTC').request).toBe('');
  });
});

describe('parseBitcoinUri', () => {
  it('reads the address, the amount and the label', () => {
    expect(parseBitcoinUri(` bitcoin:${address}?amount=0.0015&label=Rent%20%26%20bills&message=x `)).toEqual({
      address,
      amountSats: 150_000n,
      label: 'Rent & bills',
    });
    expect(parseBitcoinUri(`BITCOIN://${address}`)).toEqual({ address, amountSats: null, label: '' });
  });

  it('says what is wrong with a bad request', () => {
    expect(() => parseBitcoinUri(address)).toThrow('Not a bitcoin URI');
    expect(() => parseBitcoinUri('bitcoin:?amount=1')).toThrow('No address specified');
    expect(() => parseBitcoinUri('bitcoin:bc1-q')).toThrow('Invalid address');
    expect(() => parseBitcoinUri(`bitcoin:${address}?amount=1e3`)).toThrow('Invalid amount format');
    expect(() => parseBitcoinUri(`bitcoin:${address}?req-pop=1`)).toThrow('Required parameter not understood: req-pop');
    expect(() => parseBitcoinUri(`bitcoin:${address}?label=%E0%A4%A`)).toThrow('Invalid percent encoding');
  });

  it('knows the scheme', () => {
    expect(hasBitcoinScheme('  Bitcoin:x')).toBe(true);
    expect(hasBitcoinScheme(address)).toBe(false);
  });
});
