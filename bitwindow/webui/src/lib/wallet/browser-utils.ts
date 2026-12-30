import type { MessageInitShape } from '@bufbuild/protobuf';
import { Code, ConnectError } from '@connectrpc/connect';
import {
  type CalculateMerkleTreeResponseSchema,
  ConvertFormat,
  type ConvertResponseSchema,
} from '@/gen/utils/v1/utils_pb';
import { sha256 } from '@/lib/sha256';
import { toHex } from '@/lib/wallet/bytes';
import type { WalletNetwork } from '@/lib/wallet-core';

type MerkleTree = MessageInitShape<typeof CalculateMerkleTreeResponseSchema>;
type Converted = MessageInitShape<typeof ConvertResponseSchema>;
type Row = { label: string; value: string };

const doubleSha256 = (data: Uint8Array) => sha256(sha256(data));
const reversed = (bytes: Uint8Array) => bytes.slice().reverse();
const concat = (...parts: Uint8Array[]) => {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of parts) {
    out.set(p, at);
    at += p.length;
  }
  return out;
};

function hexBytes(hex: string): Uint8Array | null {
  if (hex.length % 2 !== 0 || !/^[0-9a-fA-F]*$/.test(hex)) {
    return null;
  }
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = Number.parseInt(hex.slice(2 * i, 2 * i + 2), 16);
  }
  return out;
}

/** The Merkle tree text, from the root down. Null rcb leaves out the RCB rows. */
export function formatMerkleTree(levels: string[][], rcb: string[][] | null): string {
  if (levels.length === 0) {
    return 'No transactions provided';
  }
  let out = 'Merkle Tree for block header hashMerkleRoot:\n\n';
  const rcbLevels = rcb ?? [];
  for (let n = levels.length - 1; n >= 0; n--) {
    const level = levels[n];
    out += `Level ${n}`;
    out += n === levels.length - 1 ? ' Merkle Root:\n' : n === 0 ? ' (TxID):\n' : ':\n';
    out += '     ';
    let count = 0;
    for (const [i, hash] of level.entries()) {
      count++;
      out += count === 2 && i !== level.length - 1 ? `${hash}, ` : `${hash} `;
      if (count === 2) {
        count = 0;
      }
    }
    if (n < rcbLevels.length && n !== levels.length - 1) {
      out += '\nRCB: ';
      for (const [i, row] of rcbLevels[n].entries()) {
        out += i === rcbLevels[n].length - 1 ? `${row}\n` : `${row},  `;
      }
      out += '\n';
    } else {
      out += '\n\n';
    }
  }
  return out;
}

/** The Merkle tree of txids in display order, by the Bitcoin rules: the last hash of an odd level pairs with itself. */
export function calculateMerkleTree(txids: string[], showRcb: boolean): MerkleTree {
  if (txids.length === 0) {
    throw new ConnectError('no transactions provided', Code.InvalidArgument);
  }
  const leaves = txids.map((txid) => {
    const bytes = hexBytes(txid);
    if (bytes === null) {
      throw new ConnectError(`invalid txid hex: ${txid}`, Code.InvalidArgument);
    }
    return bytes;
  });
  if (leaves.length === 1) {
    const levels = [[toHex(leaves[0])]];
    return {
      merkleRoot: levels[0][0],
      levels: [{ level: 0, hashes: levels[0], rcb: [] }],
      formattedText: formatMerkleTree(levels, null),
    };
  }
  const all: Uint8Array[][] = [leaves];
  let current = leaves;
  while (current.length > 1) {
    const next: Uint8Array[] = [];
    for (let i = 0; i < current.length; i += 2) {
      const a = current[i];
      const b = current[i + 1] ?? a;
      next.push(reversed(doubleSha256(concat(reversed(a), reversed(b)))));
    }
    all.push(next);
    current = next;
  }
  const levels = all.map((level) => level.map(toHex));
  const rcbLevels = all
    .filter((level) => level.length >= 2)
    .map((level) => {
      const even = level.length % 2 === 0 ? level : [...level, level[level.length - 1]];
      const rows: string[] = [];
      for (let i = 0; i < even.length; i += 2) {
        rows.push(toHex(reversed(even[i])) + toHex(reversed(even[i + 1])));
      }
      return rows;
    });
  return {
    merkleRoot: levels[levels.length - 1][0],
    levels: levels.map((hashes, level) => ({ level, hashes, rcb: rcbLevels[level] ?? [] })),
    formattedText: formatMerkleTree(levels, showRcb ? rcbLevels : null),
  };
}

const ripemdR = [
  0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 7, 4, 13, 1, 10, 6, 15, 3, 12, 0, 9, 5, 2, 14, 11, 8, 3, 10, 14, 4, 9, 15,
  8, 1, 2, 7, 0, 6, 13, 11, 5, 12, 1, 9, 11, 10, 0, 8, 12, 4, 13, 3, 7, 15, 14, 5, 6, 2, 4, 0, 5, 9, 7, 12, 2, 10, 14, 1, 3, 8,
  11, 6, 15, 13,
];
const ripemdRp = [
  5, 14, 7, 0, 9, 2, 11, 4, 13, 6, 15, 8, 1, 10, 3, 12, 6, 11, 3, 7, 0, 13, 5, 10, 14, 15, 8, 12, 4, 9, 1, 2, 15, 5, 1, 3, 7, 14,
  6, 9, 11, 8, 12, 2, 10, 0, 4, 13, 8, 6, 4, 1, 3, 11, 15, 0, 5, 12, 2, 13, 9, 7, 10, 14, 12, 15, 10, 4, 1, 5, 8, 7, 6, 2, 13,
  14, 0, 3, 9, 11,
];
const ripemdS = [
  11, 14, 15, 12, 5, 8, 7, 9, 11, 13, 14, 15, 6, 7, 9, 8, 7, 6, 8, 13, 11, 9, 7, 15, 7, 12, 15, 9, 11, 7, 13, 12, 11, 13, 6, 7,
  14, 9, 13, 15, 14, 8, 13, 6, 5, 12, 7, 5, 11, 12, 14, 15, 14, 15, 9, 8, 9, 14, 5, 6, 8, 6, 5, 12, 9, 15, 5, 11, 6, 8, 13, 12,
  5, 12, 13, 14, 11, 8, 5, 6,
];
const ripemdSp = [
  8, 9, 9, 11, 13, 15, 15, 5, 7, 7, 8, 11, 14, 14, 12, 6, 9, 13, 15, 7, 12, 8, 9, 11, 7, 7, 12, 7, 6, 15, 13, 11, 9, 7, 15, 11,
  8, 6, 6, 14, 12, 13, 5, 14, 13, 13, 7, 5, 15, 5, 8, 11, 14, 14, 6, 14, 6, 9, 12, 9, 12, 5, 15, 8, 8, 5, 12, 9, 12, 5, 14, 6,
  8, 13, 6, 5, 15, 13, 11, 11,
];
const ripemdK = [0x00000000, 0x5a827999, 0x6ed9eba1, 0x8f1bbcdc, 0xa953fd4e];
const ripemdKp = [0x50a28be6, 0x5c4dd124, 0x6d703ef3, 0x7a6d76e9, 0x00000000];

function ripemdF(j: number, x: number, y: number, z: number): number {
  if (j < 16) {
    return x ^ y ^ z;
  }
  if (j < 32) {
    return (x & y) | (~x & z);
  }
  if (j < 48) {
    return (x | ~y) ^ z;
  }
  if (j < 64) {
    return (x & z) | (y & ~z);
  }
  return x ^ (y | ~z);
}

const rotl = (x: number, n: number) => (x << n) | (x >>> (32 - n));

/** RIPEMD-160 of data. */
export function ripemd160(data: Uint8Array): Uint8Array {
  const length = Math.ceil((data.length + 9) / 64) * 64;
  const bytes = new Uint8Array(length);
  bytes.set(data);
  bytes[data.length] = 0x80;
  const view = new DataView(bytes.buffer);
  const bits = BigInt(data.length) * 8n;
  view.setUint32(length - 8, Number(bits & 0xffffffffn), true);
  view.setUint32(length - 4, Number(bits >> 32n), true);
  const h = [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0xc3d2e1f0];
  const x = new Array<number>(16);
  for (let block = 0; block < length; block += 64) {
    for (let i = 0; i < 16; i++) {
      x[i] = view.getUint32(block + 4 * i, true);
    }
    let [al, bl, cl, dl, el] = h;
    let [ar, br, cr, dr, er] = h;
    for (let j = 0; j < 80; j++) {
      const round = j >> 4;
      let t = (rotl((al + ripemdF(j, bl, cl, dl) + x[ripemdR[j]] + ripemdK[round]) | 0, ripemdS[j]) + el) | 0;
      al = el;
      el = dl;
      dl = rotl(cl, 10);
      cl = bl;
      bl = t;
      t = (rotl((ar + ripemdF(79 - j, br, cr, dr) + x[ripemdRp[j]] + ripemdKp[round]) | 0, ripemdSp[j]) + er) | 0;
      ar = er;
      er = dr;
      dr = rotl(cr, 10);
      cr = br;
      br = t;
    }
    const t = (h[1] + cl + dr) | 0;
    h[1] = (h[2] + dl + er) | 0;
    h[2] = (h[3] + el + ar) | 0;
    h[3] = (h[4] + al + br) | 0;
    h[4] = (h[0] + bl + cr) | 0;
    h[0] = t;
  }
  const out = new Uint8Array(20);
  const outView = new DataView(out.buffer);
  for (let i = 0; i < 5; i++) {
    outView.setUint32(4 * i, h[i] >>> 0, true);
  }
  return out;
}

const hash160 = (data: Uint8Array) => ripemd160(sha256(data));

const base58Alphabet = '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';

export function base58Encode(data: Uint8Array): string {
  let n = 0n;
  for (const b of data) {
    n = (n << 8n) | BigInt(b);
  }
  let out = '';
  while (n > 0n) {
    out = base58Alphabet[Number(n % 58n)] + out;
    n /= 58n;
  }
  for (const b of data) {
    if (b !== 0) {
      break;
    }
    out = `1${out}`;
  }
  return out;
}

/** Empty for a string with a character outside the alphabet, as btcutil base58.Decode. */
export function base58Decode(text: string): Uint8Array {
  let n = 0n;
  for (const c of text) {
    const digit = base58Alphabet.indexOf(c);
    if (digit < 0) {
      return new Uint8Array();
    }
    n = n * 58n + BigInt(digit);
  }
  const body: number[] = [];
  while (n > 0n) {
    body.unshift(Number(n & 0xffn));
    n >>= 8n;
  }
  let zeros = 0;
  while (zeros < text.length && text[zeros] === '1') {
    zeros++;
  }
  return new Uint8Array([...new Array<number>(zeros).fill(0), ...body]);
}

const checkEncode = (payload: Uint8Array, version: number) => {
  const versioned = concat(new Uint8Array([version]), payload);
  return base58Encode(concat(versioned, doubleSha256(versioned).subarray(0, 4)));
};

type Base58Check = { version: number; data: Uint8Array; valid: boolean };

function decodeBase58Check(text: string): Base58Check | null {
  const raw = base58Decode(text);
  if (raw.length < 5) {
    return null;
  }
  const payload = raw.subarray(0, raw.length - 4);
  const checksum = raw.subarray(raw.length - 4);
  const sum = doubleSha256(payload);
  return { version: payload[0], data: payload.subarray(1), valid: sum.subarray(0, 4).every((b, i) => b === checksum[i]) };
}

const bech32Charset = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';
const bech32Const = 1;
const bech32mConst = 0x2bc830a3;

function polymod(values: number[]): number {
  const gen = [0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3];
  let chk = 1;
  for (const v of values) {
    const top = chk >>> 25;
    chk = (((chk & 0x1ffffff) << 5) ^ v) >>> 0;
    for (let i = 0; i < 5; i++) {
      if ((top >>> i) & 1) {
        chk = (chk ^ gen[i]) >>> 0;
      }
    }
  }
  return chk;
}

const hrpExpand = (hrp: string) => [...[...hrp].map((c) => c.charCodeAt(0) >> 5), 0, ...[...hrp].map((c) => c.charCodeAt(0) & 31)];

function convertBits(data: ArrayLike<number>, from: number, to: number, pad: boolean): number[] {
  let acc = 0;
  let bits = 0;
  const out: number[] = [];
  const max = (1 << to) - 1;
  for (let i = 0; i < data.length; i++) {
    acc = (acc << from) | data[i];
    bits += from;
    while (bits >= to) {
      bits -= to;
      out.push((acc >> bits) & max);
    }
  }
  if (pad) {
    if (bits > 0) {
      out.push((acc << (to - bits)) & max);
    }
  } else if (bits >= from || ((acc << (to - bits)) & max) !== 0) {
    throw new Error('invalid padding');
  }
  return out;
}

function bech32Encode(hrp: string, data: number[], constant: number): string {
  const mod = polymod([...hrpExpand(hrp), ...data, 0, 0, 0, 0, 0, 0]) ^ constant;
  const checksum = Array.from({ length: 6 }, (_, i) => (mod >>> (5 * (5 - i))) & 31);
  return `${hrp}1${[...data, ...checksum].map((d) => bech32Charset[d]).join('')}`;
}

function bech32Decode(address: string): { data: number[]; m: boolean } {
  if (address.length > 90) {
    throw new Error('the string is too long');
  }
  const sep = address.lastIndexOf('1');
  if (sep < 1 || sep + 7 > address.length) {
    throw new Error('invalid separator position');
  }
  const hrp = address.slice(0, sep);
  const data = [...address.slice(sep + 1)].map((c) => {
    const d = bech32Charset.indexOf(c);
    if (d < 0) {
      throw new Error(`invalid character ${c}`);
    }
    return d;
  });
  const check = polymod([...hrpExpand(hrp), ...data]);
  if (check !== bech32Const && check !== bech32mConst) {
    throw new Error('invalid checksum');
  }
  return { data: data.slice(0, -6), m: check === bech32mConst };
}

function witnessProgram(address: string): Uint8Array {
  const { data, m } = bech32Decode(address);
  if (data.length === 0) {
    throw new Error('no witness version');
  }
  const version = data[0];
  if (version > 16) {
    throw new Error(`witness version ${version} is above 16`);
  }
  if (version === 0 && m) {
    throw new Error('witness version 0 needs bech32');
  }
  if (version !== 0 && !m) {
    throw new Error(`witness version ${version} needs bech32m`);
  }
  const program = convertBits(data.slice(1), 5, 8, false);
  if (program.length < 2 || program.length > 40) {
    throw new Error(`witness program has ${program.length} bytes`);
  }
  if (version === 0 && program.length !== 20 && program.length !== 32) {
    throw new Error(`version 0 program has ${program.length} bytes`);
  }
  return new Uint8Array(program);
}

const segwitAddress = (hrp: string, version: number, program: Uint8Array) =>
  bech32Encode(hrp, [version, ...convertBits(program, 8, 5, true)], version === 0 ? bech32Const : bech32mConst);

const fieldP = 2n ** 256n - 2n ** 32n - 977n;
const curveN = 0xfffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141n;
const gx = 0x79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798n;
const gy = 0x483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8n;

type Point = { x: bigint; y: bigint } | null;

const mod = (a: bigint, m = fieldP) => ((a % m) + m) % m;

function inverse(a: bigint): bigint {
  let [lo, hi] = [mod(a), fieldP];
  let [x0, x1] = [1n, 0n];
  while (lo > 1n) {
    const q = hi / lo;
    [lo, hi] = [hi - q * lo, lo];
    [x0, x1] = [x1 - q * x0, x0];
  }
  return mod(x0);
}

function add(a: Point, b: Point): Point {
  if (a === null) {
    return b;
  }
  if (b === null) {
    return a;
  }
  if (a.x === b.x && mod(a.y + b.y) === 0n) {
    return null;
  }
  const slope =
    a.x === b.x && a.y === b.y ? mod(3n * a.x * a.x * inverse(2n * a.y)) : mod((b.y - a.y) * inverse(b.x - a.x));
  const x = mod(slope * slope - a.x - b.x);
  return { x, y: mod(slope * (a.x - x) - a.y) };
}

function multiply(k: bigint, point: Point): Point {
  let out: Point = null;
  let addend = point;
  for (let e = k; e > 0n; e >>= 1n) {
    if (e & 1n) {
      out = add(out, addend);
    }
    addend = add(addend, addend);
  }
  return out;
}

const bigBytes = (n: bigint) => hexBytes(n.toString(16).padStart(64, '0')) as Uint8Array;
const bytesBig = (b: Uint8Array) => BigInt(`0x${toHex(b) || '0'}`);
const compressed = (p: { x: bigint; y: bigint }) => concat(new Uint8Array([p.y & 1n ? 3 : 2]), bigBytes(p.x));

function taggedHash(tag: string, data: Uint8Array): Uint8Array {
  const tagHash = sha256(new TextEncoder().encode(tag));
  return sha256(concat(tagHash, tagHash, data));
}

/** The x-only output key of a key-path-only Taproot output, as txscript.ComputeTaprootKeyNoScript. */
function taprootOutputKey(pub: { x: bigint; y: bigint }): Uint8Array {
  const internal = pub.y & 1n ? { x: pub.x, y: fieldP - pub.y } : pub;
  const tweak = bytesBig(taggedHash('TapTweak', bigBytes(internal.x)));
  const output = add(internal, multiply(tweak, { x: gx, y: gy }));
  if (output === null) {
    throw new Error('the tweaked key is the point at infinity');
  }
  return bigBytes(output.x);
}

type ChainParams = { privateKeyId: number; pubKeyHashId: number; hrp: string };

const chainParams: Record<WalletNetwork, ChainParams> = {
  ecash: { privateKeyId: 0x80, pubKeyHashId: 0x00, hrp: 'bc' },
  signet: { privateKeyId: 0xef, pubKeyHashId: 0x6f, hrp: 'tb' },
  regtest: { privateKeyId: 0xef, pubKeyHashId: 0x6f, hrp: 'bcrt' },
};

const formatLabels: Record<ConvertFormat, string> = {
  [ConvertFormat.AUTO]: 'Auto-detect',
  [ConvertFormat.HEX]: 'Hex',
  [ConvertFormat.BASE64]: 'Base64',
  [ConvertFormat.BASE58]: 'Base58',
  [ConvertFormat.BASE58CHECK]: 'Base58Check',
  [ConvertFormat.BECH32]: 'Bech32 / Bech32m',
  [ConvertFormat.ASCII]: 'ASCII',
  [ConvertFormat.WIF]: 'WIF private key',
  [ConvertFormat.PASSPHRASE]: 'Brainwallet passphrase',
};

const looksHex = (s: string) => s !== '' && s.length % 2 === 0 && /^[0-9a-fA-F]+$/.test(s);

function detectFormat(input: string): ConvertFormat {
  const trimmed = input.trim();
  if (trimmed === '') {
    return ConvertFormat.ASCII;
  }
  if (/^(bc|tb|bcrt)1[02-9ac-hj-np-z]{6,}$/.test(trimmed.toLowerCase())) {
    return ConvertFormat.BECH32;
  }
  const decoded = decodeBase58Check(trimmed);
  if (decoded?.valid) {
    return decoded.data.length === 32 || decoded.data.length === 33 ? ConvertFormat.WIF : ConvertFormat.BASE58CHECK;
  }
  return looksHex(trimmed) ? ConvertFormat.HEX : ConvertFormat.ASCII;
}

function strictBase64(text: string): Uint8Array {
  if (text.length % 4 !== 0 || !/^[A-Za-z0-9+/]*={0,2}$/.test(text)) {
    throw new Error('illegal base64 data');
  }
  const binary = atob(text);
  const out = Uint8Array.from(binary, (c) => c.charCodeAt(0));
  if (btoa(binary) !== text) {
    throw new Error('illegal base64 data');
  }
  return out;
}

const base64 = (data: Uint8Array) => btoa(String.fromCharCode(...data));

function converterBytes(input: string, format: ConvertFormat): Uint8Array {
  const trimmed = input.trim();
  switch (format) {
    case ConvertFormat.HEX:
      if (!looksHex(trimmed)) {
        throw new Error('not valid hex');
      }
      return hexBytes(trimmed) as Uint8Array;
    case ConvertFormat.BASE64:
      return strictBase64(trimmed.replaceAll('-', '+').replaceAll('_', '/'));
    case ConvertFormat.BASE58: {
      const raw = base58Decode(trimmed);
      if (raw.length === 0) {
        throw new Error('not valid Base58');
      }
      return raw;
    }
    case ConvertFormat.BASE58CHECK: {
      const decoded = decodeBase58Check(trimmed);
      if (decoded === null) {
        throw new Error('not valid Base58Check');
      }
      return decoded.data;
    }
    case ConvertFormat.WIF: {
      const decoded = decodeBase58Check(trimmed);
      if (decoded === null) {
        throw new Error('not valid Base58Check');
      }
      if (!decoded.valid) {
        throw new Error('WIF checksum does not match');
      }
      return decoded.data;
    }
    case ConvertFormat.BECH32:
      return witnessProgram(trimmed.toLowerCase());
    case ConvertFormat.PASSPHRASE:
      return sha256(new TextEncoder().encode(input));
    default:
      return new TextEncoder().encode(input);
  }
}

function encodings(input: string, data: Uint8Array): Row[] {
  const rows: Row[] = [
    { label: 'Hex', value: toHex(data) },
    { label: 'Base64', value: base64(data) },
    { label: 'Base58', value: base58Encode(data) },
    { label: 'Byte length', value: String(data.length) },
  ];
  if (data.every((b) => b >= 0x20 && b < 0x7f)) {
    rows.push({ label: 'ASCII', value: String.fromCharCode(...data) });
  }
  const decoded = decodeBase58Check(input.trim());
  if (decoded) {
    rows.push(
      { label: 'Base58Check version', value: `0x${decoded.version.toString(16).toUpperCase().padStart(2, '0')}` },
      { label: 'Base58Check valid', value: decoded.valid ? 'yes' : 'no' },
    );
  }
  return rows;
}

const hashes = (data: Uint8Array): Row[] => [
  { label: 'SHA-256', value: toHex(sha256(data)) },
  { label: 'SHA-256d', value: toHex(doubleSha256(data)) },
  { label: 'RIPEMD-160', value: toHex(ripemd160(data)) },
  { label: 'HASH160', value: toHex(hash160(data)) },
];

function keys(data: Uint8Array, detected: ConvertFormat, params: ChainParams): Row[] {
  if (data.length !== 32 && !(data.length === 33 && detected === ConvertFormat.WIF)) {
    return [];
  }
  const secret = data.subarray(0, 32);
  const rows: Row[] = [
    { label: 'Private key (hex)', value: toHex(secret) },
    { label: 'WIF (compressed)', value: checkEncode(concat(secret, new Uint8Array([1])), params.privateKeyId) },
    { label: 'WIF (uncompressed)', value: checkEncode(secret, params.privateKeyId) },
  ];
  const scalar = bytesBig(secret);
  if (scalar === 0n || scalar >= curveN) {
    return [...rows, { label: 'Public key', value: 'not derivable: the secret is not in the range 1 to n-1' }];
  }
  const pub = multiply(scalar, { x: gx, y: gy }) as { x: bigint; y: bigint };
  const pubHash = hash160(compressed(pub));
  return [
    ...rows,
    { label: 'Public key (compressed)', value: toHex(compressed(pub)) },
    { label: 'Public key (uncompressed)', value: toHex(concat(new Uint8Array([4]), bigBytes(pub.x), bigBytes(pub.y))) },
    { label: 'HASH160 of pubkey', value: toHex(pubHash) },
    { label: 'P2PKH address', value: checkEncode(pubHash, params.pubKeyHashId) },
    { label: 'P2WPKH address', value: segwitAddress(params.hrp, 0, pubHash) },
    { label: 'P2TR address', value: segwitAddress(params.hrp, 1, taprootOutputKey(pub)) },
  ];
}

/** Every encoding, hash and key of input read as format, on network. */
export function convert(input: string, format: ConvertFormat, network: WalletNetwork): Converted {
  if (input.trim() === '') {
    return { detected: ConvertFormat.ASCII };
  }
  const detected = format === ConvertFormat.AUTO ? detectFormat(input) : format;
  let data: Uint8Array;
  try {
    data = converterBytes(input, detected);
  } catch (err) {
    return { detected, error: `Could not read input as ${formatLabels[detected]}: ${(err as Error).message}` };
  }
  return {
    detected,
    encodings: encodings(input, data),
    hashes: hashes(data),
    keys: keys(data, detected, chainParams[network]),
  };
}
