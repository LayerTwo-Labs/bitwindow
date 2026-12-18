import { sha256 } from '@/lib/sha256';

const inputCharset = '0123456789()[],\'/*abcdefgh@:$%{}IJKLMNOPQRSTUVWXYZ&+-.;<=>?!^_|~ijklmnopqrstuvwxyzABCDEFGH`#"\\ ';
const checksumCharset = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';
const generators = [0xf5dee51989n, 0xa9fdca3312n, 0x1bab10e32dn, 0x3706b1677an, 0x644d626ffdn];

function polymod(c: bigint, value: number): bigint {
  const top = c >> 35n;
  let next = ((c & 0x7ffffffffn) << 5n) ^ BigInt(value);
  for (let i = 0; i < generators.length; i++) {
    if ((top >> BigInt(i)) & 1n) {
      next ^= generators[i];
    }
  }
  return next;
}

/** The BIP380 checksum of a descriptor body, or null when the body holds a character descriptors do not use. */
export function descriptorChecksum(body: string): string | null {
  let c = 1n;
  let cls = 0;
  let count = 0;
  for (const ch of body) {
    const pos = inputCharset.indexOf(ch);
    if (pos < 0) {
      return null;
    }
    c = polymod(c, pos & 31);
    cls = cls * 3 + (pos >> 5);
    count++;
    if (count === 3) {
      c = polymod(c, cls);
      cls = 0;
      count = 0;
    }
  }
  if (count > 0) {
    c = polymod(c, cls);
  }
  for (let i = 0; i < 8; i++) {
    c = polymod(c, 0);
  }
  c ^= 1n;
  let out = '';
  for (let j = 0; j < 8; j++) {
    out += checksumCharset[Number((c >> BigInt(5 * (7 - j))) & 31n)];
  }
  return out;
}

/** The body of a descriptor and its checksum, when it has one. */
export function splitChecksum(text: string): { body: string; checksum: string | null } {
  const trimmed = text.trim();
  const i = trimmed.lastIndexOf('#');
  return i < 0 ? { body: trimmed, checksum: null } : { body: trimmed.slice(0, i), checksum: trimmed.slice(i + 1) };
}

/** Why the checksum of one descriptor is wrong, or null when it is correct or absent. */
export function checksumError(text: string): string | null {
  const { body, checksum } = splitChecksum(text);
  if (checksum === null) {
    return null;
  }
  const want = descriptorChecksum(body);
  if (want === null) {
    return 'The descriptor holds a character that descriptors do not use';
  }
  return checksum === want ? null : 'The descriptor checksum is wrong. Check the descriptor for a typo.';
}

/** The descriptor body with its checksum added. */
export function withChecksum(body: string): string {
  const sum = descriptorChecksum(body);
  return sum === null ? body : `${body}#${sum}`;
}

/** Splits text at top-level whitespace. Whitespace inside parentheses stays in its field. */
function topLevelFields(text: string): string[] {
  const fields: string[] = [];
  let field = '';
  let depth = 0;
  for (const ch of text) {
    if (ch === '(') {
      depth++;
    } else if (ch === ')' && depth > 0) {
      depth--;
    } else if (/\s/.test(ch) && depth === 0) {
      if (field) {
        fields.push(field);
        field = '';
      }
      continue;
    }
    field += ch;
  }
  if (field) {
    fields.push(field);
  }
  return fields;
}

/** Each script descriptor in text, with labels such as "receive:" removed. */
export function descriptorTokens(text: string): string[] {
  const out: string[] = [];
  for (let field of topLevelFields(text)) {
    const open = field.indexOf('(');
    if (open < 0) {
      continue;
    }
    const colon = field.indexOf(':');
    if (colon >= 0 && colon < open) {
      field = field.slice(colon + 1);
    }
    out.push(field);
  }
  return out;
}

const noSpace = (s: string) => s.replace(/\s+/g, '');

/** One descriptor out of text that holds one descriptor, or the receive and change descriptors of one wallet. */
export function joinDescriptorPair(text: string): { descriptor: string } | { error: string } {
  const tokens = descriptorTokens(text);
  if (tokens.length === 0) {
    return { descriptor: text.trim() };
  }
  if (tokens.length === 1) {
    return { descriptor: tokens[0] };
  }
  if (tokens.length > 2) {
    return { error: 'Paste one descriptor, or one receive and one change descriptor' };
  }
  for (const t of tokens) {
    const err = checksumError(t);
    if (err) {
      return { error: err };
    }
  }
  let receive = noSpace(splitChecksum(tokens[0]).body);
  let change = noSpace(splitChecksum(tokens[1]).body);
  if (receive.includes('/1/*')) {
    [receive, change] = [change, receive];
  }
  if (!receive.includes('/0/*') || receive.replaceAll('/0/*', '/1/*') !== change) {
    return { error: 'The two descriptors must be the receive (/0/*) and change (/1/*) descriptors of one wallet' };
  }
  return { descriptor: receive };
}

const privateKey = /^(?:[xyztuvYZUV]prv[1-9A-HJ-NP-Za-km-z]{50,120}|[5KLc9][1-9A-HJ-NP-Za-km-z]{50,51})$/;
const extendedKey = /[xyztuvYZUV](?:pub|prv)[1-9A-HJ-NP-Za-km-z]{50,120}/g;

/** True when text holds a private key: an extended private key or a WIF key. */
export function holdsPrivateKey(text: string): boolean {
  for (const m of text.matchAll(extendedKey)) {
    if (m[0].slice(1, 4) === 'prv') {
      return true;
    }
  }
  return text.split(/[\s(),[\]/#]+/).some((t) => privateKey.test(t));
}

const base58Alphabet = '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';

export function base58Decode(text: string): Uint8Array | null {
  let n = 0n;
  for (const ch of text) {
    const v = base58Alphabet.indexOf(ch);
    if (v < 0) {
      return null;
    }
    n = n * 58n + BigInt(v);
  }
  const bytes: number[] = [];
  while (n > 0n) {
    bytes.unshift(Number(n & 0xffn));
    n >>= 8n;
  }
  for (const ch of text) {
    if (ch !== '1') {
      break;
    }
    bytes.unshift(0);
  }
  return new Uint8Array(bytes);
}

export function base58Encode(bytes: Uint8Array): string {
  let n = 0n;
  for (const b of bytes) {
    n = (n << 8n) | BigInt(b);
  }
  let out = '';
  while (n > 0n) {
    out = base58Alphabet[Number(n % 58n)] + out;
    n /= 58n;
  }
  for (const b of bytes) {
    if (b !== 0) {
      break;
    }
    out = `1${out}`;
  }
  return out;
}

const doubleSha = (data: Uint8Array) => sha256(sha256(data));

/** Base58Check: the payload with the first four bytes of its double SHA-256 after it. */
export function base58CheckEncode(payload: Uint8Array): string {
  const out = new Uint8Array(payload.length + 4);
  out.set(payload);
  out.set(doubleSha(payload).slice(0, 4), payload.length);
  return base58Encode(out);
}

export function base58CheckDecode(text: string): Uint8Array | null {
  const raw = base58Decode(text);
  if (!raw || raw.length < 5) {
    return null;
  }
  const payload = raw.slice(0, -4);
  const sum = doubleSha(payload);
  return raw.slice(-4).every((b, i) => b === sum[i]) ? payload : null;
}

/** SLIP-0132 public versions and the BIP32 version each one stands for. */
const publicVersions: Record<string, number> = {
  xpub: 0x0488b21e,
  ypub: 0x0488b21e,
  zpub: 0x0488b21e,
  Ypub: 0x0488b21e,
  Zpub: 0x0488b21e,
  tpub: 0x043587cf,
  upub: 0x043587cf,
  vpub: 0x043587cf,
  Upub: 0x043587cf,
  Vpub: 0x043587cf,
};

/** The xpub or tpub form of a SLIP-0132 public key, or null when the key is not a valid extended public key. */
export function canonicalXpub(key: string): string | null {
  const version = publicVersions[key.slice(0, 4)];
  const payload = version === undefined ? null : base58CheckDecode(key);
  if (!payload || payload.length !== 78) {
    return null;
  }
  const out = payload.slice();
  new DataView(out.buffer).setUint32(0, version);
  return base58CheckEncode(out);
}

/** The depth byte of an extended key, or null when the key does not decode. */
export function extendedKeyDepth(key: string): number | null {
  const payload = base58CheckDecode(key);
  return payload && payload.length === 78 ? payload[4] : null;
}

/** Descriptor script types: single-sig wpkh | sh-wpkh | pkh | tr, multisig wsh | sh-wsh | sh | tr. */
export type DescriptorScript = 'wpkh' | 'sh-wpkh' | 'pkh' | 'tr' | 'wsh' | 'sh-wsh' | 'sh';

/** One key of a descriptor that names its account key. */
export type DescriptorKey = { xpub: string; fingerprint: string; originPath: string };

/** The policy of a descriptor that holds only public account keys. */
export type DescriptorPolicy = {
  multisig: boolean;
  scriptType: DescriptorScript;
  m: number;
  n: number;
  keys: DescriptorKey[];
  descriptor: string;
};

/** BIP341 NUMS point: a taproot internal key with no known private key. */
export const numsInternalKey = '50929b74c1a04954b78b4b6035e97a5e078a5a0f28ec96d547bfee9ace803ac0';

function unwrap(body: string, prefix: string): string | null {
  return body.startsWith(prefix) && body.endsWith(')') ? body.slice(prefix.length, -1) : null;
}

function readKey(expr: string): DescriptorKey | string {
  let rest = expr.trim();
  let fingerprint = '';
  let originPath = '';
  if (rest.startsWith('[')) {
    const end = rest.indexOf(']');
    if (end < 0) {
      return 'A key origin has no closing bracket';
    }
    const origin = rest.slice(1, end).replace(/[hH]/g, "'");
    rest = rest.slice(end + 1);
    const slash = origin.indexOf('/');
    fingerprint = (slash < 0 ? origin : origin.slice(0, slash)).toLowerCase();
    originPath = slash < 0 ? '' : origin.slice(slash + 1);
    if (!/^[0-9a-f]{8}$/.test(fingerprint) || (originPath !== '' && !/^\d+'?(?:\/\d+'?)*$/.test(originPath))) {
      return `The key origin [${origin}] must be an 8-character hex fingerprint and a derivation path`;
    }
  }
  const slash = rest.indexOf('/');
  const token = slash < 0 ? rest : rest.slice(0, slash);
  const suffix = slash < 0 ? '' : rest.slice(slash);
  if (privateKey.test(token)) {
    return 'The descriptor holds a private key';
  }
  if (suffix !== '' && suffix !== '/0/*' && suffix !== '/<0;1>/*') {
    return 'A key derives more steps after the account key';
  }
  const xpub = canonicalXpub(token);
  if (!xpub) {
    return `${token.slice(0, 12)}… is not a valid extended public key`;
  }
  return { xpub, fingerprint, originPath };
}

function readKeys(exprs: string[]): DescriptorKey[] | string {
  const keys: DescriptorKey[] = [];
  for (const e of exprs) {
    const k = readKey(e);
    if (typeof k === 'string') {
      return k;
    }
    keys.push(k);
  }
  return keys;
}

function multisigPolicy(args: string, scriptType: DescriptorScript, descriptor: string): DescriptorPolicy | string {
  const parts = args.split(',');
  if (parts.length < 2) {
    return 'sortedmulti needs a threshold and at least one key';
  }
  const m = Number(parts[0].trim());
  const keys = readKeys(parts.slice(1));
  if (typeof keys === 'string') {
    return keys;
  }
  if (!Number.isInteger(m) || m < 1 || m > keys.length) {
    return `The threshold ${parts[0].trim()} does not fit ${keys.length} keys`;
  }
  return { multisig: true, scriptType, m, n: keys.length, keys, descriptor };
}

/**
 * The policy of a descriptor with public keys: single-sig wpkh, sh(wpkh), pkh,
 * tr, or sortedmulti in wsh, sh(wsh), sh or tr. Gives the reason as a string
 * when the descriptor does not read.
 */
export function parseDescriptor(text: string): DescriptorPolicy | string {
  const joined = joinDescriptorPair(text);
  if ('error' in joined) {
    return joined.error;
  }
  const err = checksumError(joined.descriptor);
  if (err) {
    return err;
  }
  const body = noSpace(splitChecksum(joined.descriptor).body);
  const descriptor = withChecksum(body);
  if (body === '') {
    return 'The descriptor is empty';
  }
  const single = (scriptType: DescriptorScript, inner: string | null): DescriptorPolicy | string => {
    if (inner === null || inner.includes(',')) {
      return 'The descriptor does not read';
    }
    const keys = readKeys([inner]);
    return typeof keys === 'string' ? keys : { multisig: false, scriptType, m: 1, n: 1, keys, descriptor };
  };
  if (body.startsWith('wsh(sortedmulti(')) {
    const inner = unwrap(body, 'wsh(');
    const args = inner && unwrap(inner, 'sortedmulti(');
    return args ? multisigPolicy(args, 'wsh', descriptor) : 'The descriptor does not read';
  }
  if (body.startsWith('sh(wsh(sortedmulti(')) {
    const inner = unwrap(body, 'sh(');
    const wsh = inner && unwrap(inner, 'wsh(');
    const args = wsh && unwrap(wsh, 'sortedmulti(');
    return args ? multisigPolicy(args, 'sh-wsh', descriptor) : 'The descriptor does not read';
  }
  if (body.startsWith('sh(sortedmulti(')) {
    const inner = unwrap(body, 'sh(');
    const args = inner && unwrap(inner, 'sortedmulti(');
    return args ? multisigPolicy(args, 'sh', descriptor) : 'The descriptor does not read';
  }
  if (body.startsWith('tr(')) {
    const inner = unwrap(body, 'tr(');
    if (inner?.includes('sortedmulti_a(')) {
      const comma = inner.indexOf(',');
      const args = unwrap(inner.slice(comma + 1), 'sortedmulti_a(');
      if (inner.slice(0, comma) !== numsInternalKey || !args) {
        return 'A taproot multisig descriptor needs the NUMS internal key';
      }
      return multisigPolicy(args, 'tr', descriptor);
    }
    return single('tr', inner);
  }
  if (body.startsWith('sh(wpkh(')) {
    const inner = unwrap(body, 'sh(');
    return single('sh-wpkh', inner && unwrap(inner, 'wpkh('));
  }
  if (body.startsWith('wpkh(')) {
    return single('wpkh', unwrap(body, 'wpkh('));
  }
  if (body.startsWith('pkh(')) {
    return single('pkh', unwrap(body, 'pkh('));
  }
  if (body.startsWith('wsh(') || body.startsWith('multi(') || body.startsWith('combo(')) {
    return 'Only single-sig and sortedmulti descriptors work here';
  }
  return 'The descriptor does not read';
}
