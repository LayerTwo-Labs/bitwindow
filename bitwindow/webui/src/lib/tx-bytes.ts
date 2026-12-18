/** One labeled field of a raw transaction, at its byte offset. */
export type TxByteField = { offset: number; hex: string; label: string; value?: string };

export type ParsedTransaction = {
  fields: TxByteField[];
  isSegwit: boolean;
  inputCount: number;
  outputCount: number;
};

export class TxParseError extends Error {}

type Read = { offset: number; hex: string; value: bigint };

class ByteReader {
  private pos = 0;

  constructor(private readonly bytes: number[]) {}

  get remaining(): number {
    return this.bytes.length - this.pos;
  }

  peek(ahead: number): number {
    return this.bytes[this.pos + ahead];
  }

  private need(n: number) {
    if (this.remaining < n) {
      throw new TxParseError(`unexpected end of data: need ${n} byte(s), have ${this.remaining}`);
    }
  }

  private hexOf(start: number, n: number): string {
    return this.bytes
      .slice(start, start + n)
      .map((b) => b.toString(16).padStart(2, '0'))
      .join('');
  }

  read(n: number): Read {
    this.need(n);
    const start = this.pos;
    this.pos += n;
    return { offset: start, hex: this.hexOf(start, n), value: 0n };
  }

  readLE(n: number): Read {
    this.need(n);
    const start = this.pos;
    let value = 0n;
    for (let i = 0; i < n; i++) {
      value |= BigInt(this.bytes[start + i]) << BigInt(8 * i);
    }
    this.pos += n;
    return { offset: start, hex: this.hexOf(start, n), value };
  }

  readVarint(): Read {
    this.need(1);
    const start = this.pos;
    const prefix = this.bytes[start];
    if (prefix < 0xfd) {
      this.pos += 1;
      return { offset: start, hex: this.hexOf(start, 1), value: BigInt(prefix) };
    }
    const count = prefix === 0xfd ? 2 : prefix === 0xfe ? 4 : 8;
    this.need(1 + count);
    let value = 0n;
    for (let i = 0; i < count; i++) {
      value |= BigInt(this.bytes[start + 1 + i]) << BigInt(8 * i);
    }
    this.pos += 1 + count;
    return { offset: start, hex: this.hexOf(start, 1 + count), value };
  }
}

function reverseHex(hex: string): string {
  return (hex.match(/../g) ?? []).reverse().join('');
}

/** Splits a raw transaction into labeled byte fields. It throws a TxParseError on bad or short input. */
export function parseTransactionHex(rawHex: string): ParsedTransaction {
  const hex = rawHex.trim().toLowerCase();
  if (hex === '') {
    throw new TxParseError('empty transaction hex');
  }
  if (hex.length % 2 === 1) {
    throw new TxParseError('odd-length hex string');
  }
  if (!/^[0-9a-f]+$/.test(hex)) {
    throw new TxParseError('non-hex characters in input');
  }
  const bytes: number[] = [];
  for (let i = 0; i < hex.length; i += 2) {
    bytes.push(Number.parseInt(hex.slice(i, i + 2), 16));
  }
  const reader = new ByteReader(bytes);
  const fields: TxByteField[] = [];
  const add = (r: Read, label: string, value?: string) => fields.push({ offset: r.offset, hex: r.hex, label, value });
  const count = (r: Read) => {
    if (r.value > BigInt(reader.remaining)) {
      throw new TxParseError(`unexpected end of data: need ${r.value} byte(s), have ${reader.remaining}`);
    }
    return Number(r.value);
  };

  const version = reader.readLE(4);
  add(version, 'Version', `${version.value}`);

  let isSegwit = false;
  if (reader.remaining >= 2 && reader.peek(0) === 0x00 && reader.peek(1) === 0x01) {
    add(reader.read(2), 'SegWit marker + flag', '0001');
    isSegwit = true;
  }

  const inputs = reader.readVarint();
  add(inputs, 'Input count', `${inputs.value}`);
  const inputCount = count(inputs);
  for (let i = 0; i < inputCount; i++) {
    const txid = reader.read(32);
    add(txid, `Input #${i} prevout txid`, reverseHex(txid.hex));
    const vout = reader.readLE(4);
    add(vout, `Input #${i} prevout vout`, `${vout.value}`);
    const scriptLen = reader.readVarint();
    add(scriptLen, `Input #${i} scriptSig length`, `${scriptLen.value}`);
    if (scriptLen.value > 0n) {
      add(reader.read(count(scriptLen)), `Input #${i} scriptSig`);
    }
    const sequence = reader.readLE(4);
    add(sequence, `Input #${i} sequence`, `${sequence.value}`);
  }

  const outputs = reader.readVarint();
  add(outputs, 'Output count', `${outputs.value}`);
  const outputCount = count(outputs);
  for (let i = 0; i < outputCount; i++) {
    const value = reader.readLE(8);
    add(value, `Output #${i} value (sats)`, `${value.value}`);
    const scriptLen = reader.readVarint();
    add(scriptLen, `Output #${i} scriptPubKey length`, `${scriptLen.value}`);
    if (scriptLen.value > 0n) {
      add(reader.read(count(scriptLen)), `Output #${i} scriptPubKey`);
    }
  }

  if (isSegwit) {
    for (let i = 0; i < inputCount; i++) {
      const items = reader.readVarint();
      add(items, `Input #${i} witness item count`, `${items.value}`);
      const itemCount = count(items);
      for (let j = 0; j < itemCount; j++) {
        const itemLen = reader.readVarint();
        add(itemLen, `Input #${i} witness[${j}] length`, `${itemLen.value}`);
        if (itemLen.value > 0n) {
          add(reader.read(count(itemLen)), `Input #${i} witness[${j}]`);
        }
      }
    }
  }

  const locktime = reader.readLE(4);
  add(locktime, 'Lock time', `${locktime.value}`);
  if (reader.remaining !== 0) {
    throw new TxParseError(`${reader.remaining} trailing byte(s) after lock time`);
  }
  return { fields, isSegwit, inputCount, outputCount };
}

export function fieldBytes(fields: TxByteField[]): number {
  return fields.reduce((sum, f) => sum + f.hex.length / 2, 0);
}
