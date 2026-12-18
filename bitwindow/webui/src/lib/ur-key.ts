import { base58CheckEncode } from '@/lib/descriptor';
import { UrDecoder } from '@/lib/ur';

/** One extended public key read out of a QR code or a wallet export file. */
export type UrKey = {
  xpub: string;
  fingerprint?: string;
  originPath?: string;
  name?: string;
  /** UR output script tag (400-410) that wrapped the key. */
  scriptTag?: number;
};

class CborTag {
  constructor(
    readonly tag: number,
    readonly value: unknown,
  ) {}
}

class CborReader {
  private pos = 0;
  constructor(private readonly data: Uint8Array) {}

  read(): unknown {
    if (this.pos >= this.data.length) {
      throw new Error('cbor ends early');
    }
    const initial = this.data[this.pos++];
    switch (initial >> 5) {
      case 0:
        return this.argument(initial);
      case 1:
        return -1 - this.argument(initial);
      case 2:
        return this.bytes(this.argument(initial));
      case 3:
        return new TextDecoder().decode(this.bytes(this.argument(initial)));
      case 4:
        return Array.from({ length: this.argument(initial) }, () => this.read());
      case 5: {
        const map = new Map<unknown, unknown>();
        const length = this.argument(initial);
        for (let i = 0; i < length; i++) {
          const key = this.read();
          map.set(key, this.read());
        }
        return map;
      }
      case 6:
        return new CborTag(this.argument(initial), this.read());
      default:
        return this.simple(initial);
    }
  }

  private simple(initial: number): unknown {
    switch (initial & 0x1f) {
      case 20:
        return false;
      case 21:
        return true;
      case 22:
      case 23:
        return null;
      default:
        throw new Error('unsupported cbor simple value');
    }
  }

  private bytes(length: number): Uint8Array {
    if (this.pos + length > this.data.length) {
      throw new Error('cbor ends early');
    }
    const out = this.data.slice(this.pos, this.pos + length);
    this.pos += length;
    return out;
  }

  private argument(initial: number): number {
    const ai = initial & 0x1f;
    if (ai < 24) {
      return ai;
    }
    const size = { 24: 1, 25: 2, 26: 4, 27: 8 }[ai];
    if (size === undefined) {
      throw new Error('unsupported cbor argument');
    }
    let v = 0;
    for (const b of this.bytes(size)) {
      v = v * 256 + b;
    }
    return v;
  }
}

const canonicalTag = (tag: number) => (tag >= 40303 && tag <= 40311 ? tag - 40000 : tag);
const isScriptTag = (tag: number) => tag >= 400 && tag <= 410;
const untag = (node: unknown) => (node instanceof CborTag ? node.value : node);
const hex32 = (v: number) => v.toString(16).padStart(8, '0');

/** UR script tags that hold scriptType, best first. */
export function preferredScriptTags(scriptType: string): number[] {
  switch (scriptType) {
    case 'wsh':
      return [401, 410, 407, 406];
    case 'sh-wsh':
    case 'sh':
      return [400];
    case 'tr':
      return [409];
    case 'sh-wpkh':
      return [400, 404];
    case 'pkh':
      return [403];
    default:
      return [404];
  }
}

/** The key that matches scriptType, or the first key when none match. */
export function pickKeyForScriptType(keys: UrKey[], scriptType: string): UrKey | null {
  for (const tag of preferredScriptTags(scriptType)) {
    const key = keys.find((k) => k.scriptTag === tag);
    if (key) {
      return key;
    }
  }
  return keys[0] ?? null;
}

function keyPath(components: unknown[]): string | undefined {
  const parts: string[] = [];
  for (let i = 0; i + 1 < components.length; i += 2) {
    const index = components[i];
    if (typeof index !== 'number') {
      return undefined;
    }
    parts.push(components[i + 1] === true ? `${index}'` : `${index}`);
  }
  return parts.join('/');
}

function lastChildNumber(components: unknown[]): number {
  if (components.length < 2) {
    return 0;
  }
  const index = components[components.length - 2];
  if (typeof index !== 'number') {
    return 0;
  }
  return components[components.length - 1] === true ? (index | 0x80000000) >>> 0 : index;
}

function hdKeyFromMap(map: Map<unknown, unknown>, scriptTag?: number, accountFingerprint?: number): UrKey | null {
  const keyData = map.get(3);
  const chainCode = map.get(4);
  if (!(keyData instanceof Uint8Array) || keyData.length !== 33) {
    return null;
  }
  if (!(chainCode instanceof Uint8Array) || chainCode.length !== 32) {
    return null;
  }
  if (map.get(2) === true) {
    return null;
  }
  const origin = untag(map.get(6));
  const components = origin instanceof Map ? origin.get(1) : undefined;
  const list = Array.isArray(components) ? components : null;
  const depth = origin instanceof Map && typeof origin.get(3) === 'number' ? (origin.get(3) as number) : list ? Math.floor(list.length / 2) : 0;
  const originFingerprint = origin instanceof Map && typeof origin.get(2) === 'number' ? (origin.get(2) as number) : undefined;
  const parent = typeof map.get(8) === 'number' ? (map.get(8) as number) : 0;
  const useInfo = untag(map.get(5));
  const testnet = useInfo instanceof Map && useInfo.get(2) === 1;

  const payload = new Uint8Array(78);
  const view = new DataView(payload.buffer);
  view.setUint32(0, testnet ? 0x043587cf : 0x0488b21e);
  payload[4] = depth & 0xff;
  view.setUint32(5, parent >>> 0);
  view.setUint32(9, list ? lastChildNumber(list) : 0);
  payload.set(chainCode, 13);
  payload.set(keyData, 45);

  const fingerprint = originFingerprint ?? accountFingerprint;
  const name = map.get(9);
  return {
    xpub: base58CheckEncode(payload),
    fingerprint: fingerprint === undefined ? undefined : hex32(fingerprint),
    originPath: list ? keyPath(list) : undefined,
    name: typeof name === 'string' ? name : undefined,
    scriptTag,
  };
}

function collectAccount(value: unknown, out: UrKey[]) {
  if (!(value instanceof Map)) {
    return;
  }
  const fp = value.get(1);
  collectKeys(value.get(2), undefined, typeof fp === 'number' ? fp : undefined, out);
}

function collectKeys(node: unknown, scriptTag: number | undefined, accountFingerprint: number | undefined, out: UrKey[]) {
  if (node instanceof CborTag) {
    const tag = canonicalTag(node.tag);
    if (tag === 311) {
      collectAccount(node.value, out);
      return;
    }
    collectKeys(node.value, scriptTag ?? (isScriptTag(tag) ? tag : undefined), accountFingerprint, out);
    return;
  }
  if (Array.isArray(node)) {
    for (const item of node) {
      collectKeys(item, scriptTag, accountFingerprint, out);
    }
    return;
  }
  if (node instanceof Map) {
    const key = hdKeyFromMap(node, scriptTag, accountFingerprint);
    if (key) {
      out.push(key);
      return;
    }
    for (const value of node.values()) {
      collectKeys(value, scriptTag, accountFingerprint, out);
    }
  }
}

function isUntaggedAccount(node: unknown, urType?: string): boolean {
  if (!(node instanceof Map) || node.has(3) || !Array.isArray(node.get(2))) {
    return false;
  }
  return urType === undefined || urType.endsWith('account');
}

/** Every extended public key of an assembled UR message: crypto-hdkey, crypto-output, crypto-account or bytes. */
export function parseUrKeyMessage(message: Uint8Array, urType?: string): UrKey[] {
  const root = new CborReader(message).read();
  const keys: UrKey[] = [];
  if (isUntaggedAccount(root, urType)) {
    collectAccount(root, keys);
  } else {
    collectKeys(root, undefined, undefined, keys);
  }
  if (keys.length > 0) {
    return keys;
  }
  if (root instanceof Uint8Array) {
    return parseKeyText(new TextDecoder().decode(root));
  }
  return typeof root === 'string' ? parseKeyText(root) : [];
}

function stringField(map: Record<string, unknown>, names: string[]): string | undefined {
  for (const name of names) {
    const v = map[name];
    if (typeof v === 'string' && v !== '') {
      return v;
    }
  }
  return undefined;
}

function scriptTagForName(name: unknown): number | undefined {
  if (typeof name !== 'string') {
    return undefined;
  }
  switch (name.toLowerCase()) {
    case 'p2pkh':
      return 403;
    case 'p2sh':
    case 'p2wpkh-p2sh':
    case 'p2sh-p2wpkh':
    case 'p2wsh-p2sh':
    case 'p2sh-p2wsh':
      return 400;
    case 'p2wpkh':
      return 404;
    case 'p2wsh':
      return 401;
    case 'p2tr':
      return 409;
    default:
      return undefined;
  }
}

const stripMaster = (path: string) => (path.startsWith('m/') || path.startsWith('M/') ? path.slice(2) : path);

/** Every key of a wallet export file: a Coldcard or Passport export, or the flat one-key form. Throws on bad JSON. */
export function parseWalletExportJson(text: string): UrKey[] {
  const keys: UrKey[] = [];
  const trimmed = text.trim();
  if (!trimmed.startsWith('{')) {
    return keys;
  }
  const decoded: unknown = JSON.parse(trimmed);
  if (typeof decoded !== 'object' || decoded === null || Array.isArray(decoded)) {
    return keys;
  }
  const root = decoded as Record<string, unknown>;
  const master = stringField(root, ['xfp', 'master_fingerprint', 'fingerprint']);
  const flat = stringField(root, ['xpub', 'extended_public_key', 'pubkey']);
  if (flat) {
    const path = stringField(root, ['deriv', 'path', 'derivation_path', 'bip32_path', 'origin_path', 'origin']);
    keys.push({
      xpub: flat,
      fingerprint: master,
      originPath: path === undefined ? undefined : stripMaster(path),
      name: stringField(root, ['owner', 'name']),
    });
  }
  for (const value of Object.values(root)) {
    if (typeof value !== 'object' || value === null || Array.isArray(value)) {
      continue;
    }
    const block = value as Record<string, unknown>;
    if (typeof block.xpub !== 'string' || block.xpub === '') {
      continue;
    }
    keys.push({
      xpub: block.xpub,
      fingerprint: stringField(block, ['xfp']) ?? master,
      originPath: typeof block.deriv === 'string' ? stripMaster(block.deriv) : undefined,
      name: stringField(block, ['name']),
      scriptTag: scriptTagForName(block.name),
    });
  }
  return keys;
}

export const xpubPattern = /^[xyztuvYZUV]pub[1-9A-HJ-NP-Za-km-z]{50,120}$/;
export const keyExpressionPattern = /^\[([0-9a-fA-F]{8})(?:\/([^\]]*))?\](.+)$/;

/** The key of a one-frame QR text: [fingerprint/origin]xpub, a bare xpub, or a wallet export in JSON. */
export function parseKeyText(raw: string): UrKey[] {
  const trimmed = raw.trim();
  if (trimmed.startsWith('{')) {
    try {
      return parseWalletExportJson(trimmed);
    } catch {
      return [];
    }
  }
  const match = keyExpressionPattern.exec(trimmed);
  if (match) {
    const xpub = match[3].trim();
    return xpubPattern.test(xpub) ? [{ xpub, fingerprint: match[1].toLowerCase(), originPath: match[2] || undefined }] : [];
  }
  return xpubPattern.test(trimmed) ? [{ xpub: trimmed }] : [];
}

const noKey = 'That QR code holds no extended public key';

/** Feeds one scanned QR text to the key scan. A frame of another export starts a new capture. */
export function scanKeyFrame(decoder: UrDecoder, raw: string, scriptType: string): { decoder: UrDecoder; done: UrKey | null; note: string | null } {
  const text = raw.trim();
  if (!text.toLowerCase().startsWith('ur:')) {
    const key = pickKeyForScriptType(parseKeyText(text), scriptType);
    return { decoder, done: key, note: key ? null : noKey };
  }
  let current = decoder;
  try {
    current.receive(text);
  } catch {
    current = new UrDecoder(null);
    try {
      current.receive(text);
    } catch {
      return { decoder: current, done: null, note: null };
    }
  }
  if (current.type === 'crypto-psbt') {
    return { decoder: new UrDecoder(null), done: null, note: 'That QR code holds a transaction, not a key' };
  }
  if (!current.complete) {
    return { decoder: current, done: null, note: null };
  }
  try {
    const key = pickKeyForScriptType(parseUrKeyMessage(current.message(), current.type ?? undefined), scriptType);
    return key ? { decoder: current, done: key, note: null } : { decoder: new UrDecoder(null), done: null, note: noKey };
  } catch (err) {
    return {
      decoder: new UrDecoder(null),
      done: null,
      note: `Could not read the QR code: ${err instanceof Error ? err.message : String(err)}`,
    };
  }
}
