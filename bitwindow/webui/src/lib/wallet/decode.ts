import type { MessageInitShape } from '@bufbuild/protobuf';
import { DecodedForm, type DecodeTransactionResponseSchema } from '@/gen/walletmanager/v1/walletmanager_pb';
import { sha256 } from '@/lib/sha256';
import { fromHex, toHex } from '@/lib/wallet/bytes';

export type DecodedTransaction = MessageInitShape<typeof DecodeTransactionResponseSchema>;

class Reader {
  pos = 0;

  constructor(private readonly bytes: Uint8Array) {}

  take(n: number): Uint8Array {
    if (this.pos + n > this.bytes.length) {
      throw new Error('the raw transaction ends too soon');
    }
    const out = this.bytes.subarray(this.pos, this.pos + n);
    this.pos += n;
    return out;
  }

  le(n: number): bigint {
    let value = 0n;
    for (const [i, b] of this.take(n).entries()) {
      value |= BigInt(b) << BigInt(8 * i);
    }
    return value;
  }

  varint(): number {
    const first = Number(this.le(1));
    if (first < 0xfd) {
      return first;
    }
    return Number(this.le(first === 0xfd ? 2 : first === 0xfe ? 4 : 8));
  }

  script(): Uint8Array {
    return this.take(this.varint());
  }
}

const reversedHex = (bytes: Uint8Array) => toHex(bytes.slice().reverse());

/** Decodes a raw L1 transaction in hex with no node. Input values and addresses stay unknown. */
export function decodeRawTransaction(hex: string, form: DecodedForm = DecodedForm.RAW_TX): DecodedTransaction {
  const raw = hex.trim();
  const bytes = fromHex(raw);
  const r = new Reader(bytes);
  const version = Number(BigInt.asIntN(32, r.le(4)));
  const segwit = bytes[r.pos] === 0 && bytes[r.pos + 1] === 1;
  const bodyStart = segwit ? r.pos + 2 : r.pos;
  r.pos = bodyStart;
  const inputs = Array.from({ length: r.varint() }, (_, index) => {
    const prev = r.take(32);
    const prevVout = Number(r.le(4));
    const scriptSig = r.script();
    return {
      index,
      prevTxid: reversedHex(prev),
      prevVout: prevVout | 0,
      scriptSigHex: toHex(scriptSig),
      sequence: r.le(4),
      isCoinbase: prev.every((b) => b === 0) && prevVout === 0xffffffff,
      witness: [] as string[],
    };
  });
  const outputs = Array.from({ length: r.varint() }, (_, index) => {
    const valueSats = r.le(8);
    return { index, valueSats, scriptPubkeyHex: toHex(r.script()) };
  });
  const bodyEnd = r.pos;
  if (segwit) {
    for (const input of inputs) {
      input.witness = Array.from({ length: r.varint() }, () => toHex(r.script()));
    }
  }
  const locktimeStart = r.pos;
  const locktime = Number(r.le(4));
  if (r.pos !== bytes.length) {
    throw new Error('the raw transaction has bytes after its lock time');
  }
  const stripped = new Uint8Array([...bytes.subarray(0, 4), ...bytes.subarray(bodyStart, bodyEnd), ...bytes.subarray(locktimeStart)]);
  const weight = stripped.length * 3 + bytes.length;
  return {
    form,
    txid: reversedHex(sha256(sha256(stripped))),
    version,
    locktime,
    sizeBytes: bytes.length,
    vsizeVbytes: Math.ceil(weight / 4),
    weightWu: weight,
    inputs,
    outputs,
    totalOutputSats: outputs.reduce((sum, o) => sum + o.valueSats, 0n),
    raw,
  };
}
