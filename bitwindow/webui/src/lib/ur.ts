const urType = 'crypto-psbt';

const words =
  'ableacidalsoapexaquaarchatomauntawayaxisbackbaldbarnbeltbetabias' +
  'bluebodybragbrewbulbbuzzcalmcashcatschefcityclawcodecolacookcost' +
  'cruxcurlcuspcyandarkdatadaysdelidicedietdoordowndrawdropdrumdull' +
  'dutyeacheasyechoedgeepicevenexamexiteyesfactfairfernfigsfilmfish' +
  'fizzflapflewfluxfoxyfreefrogfuelfundgalagamegeargemsgiftgirlglow' +
  'goodgraygrimgurugushgyrohalfhanghardhawkheathelphighhillholyhope' +
  'hornhutsicedideaidleinchinkyintoirisironitemjadejazzjoinjoltjowl' +
  'judojugsjumpjunkjurykeepkenokeptkeyskickkilnkingkitekiwiknoblamb' +
  'lavalazyleaflegsliarlimplionlistlogoloudloveluaulucklungmainmany' +
  'mathmazememomenumeowmildmintmissmonknailnavyneednewsnextnoonnote' +
  'numbobeyoboeomitonyxopenovalowlspaidpartpeckplaypluspoempoolpose' +
  'puffpumapurrquadquizraceramprealredorichroadrockroofrubyruinruns' +
  'rustsafesagascarsetssilkskewslotsoapsolosongstubsurfswantacotask' +
  'taxitenttiedtimetinytoiltombtoystriptunatwinuglyundouniturgeuser' +
  'vastveryvetovialvibeviewvisavoidvowswallwandwarmwaspwavewaxywebs' +
  'whatwhenwhizwolfworkyankyawnyellyogayurtzapszerozestzinczonezoom';

const minimalWords = Array.from({ length: 256 }, (_, i) => words[i * 4] + words[i * 4 + 3]);
const minimalIndex = new Map(minimalWords.map((w, i) => [w, i]));

const crcTable = Array.from({ length: 256 }, (_, n) => {
  let c = n;
  for (let k = 0; k < 8; k++) {
    c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  }
  return c >>> 0;
});

export function crc32(data: Uint8Array): number {
  let crc = 0xffffffff;
  for (const b of data) {
    crc = crcTable[(crc ^ b) & 0xff] ^ (crc >>> 8);
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function concat(...parts: Uint8Array[]): Uint8Array {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of parts) {
    out.set(p, at);
    at += p.length;
  }
  return out;
}

function uint32(value: number): Uint8Array {
  return new Uint8Array([(value >>> 24) & 0xff, (value >>> 16) & 0xff, (value >>> 8) & 0xff, value & 0xff]);
}

/** Minimal ByteWords (BCR-2020-012) of the payload and its CRC32. */
export function bytewordsEncode(payload: Uint8Array): string {
  return Array.from(concat(payload, uint32(crc32(payload))), (b) => minimalWords[b]).join('');
}

export function bytewordsDecode(text: string): Uint8Array {
  const s = text.toLowerCase();
  if (s.length % 2 !== 0 || s.length < 2) {
    throw new Error('invalid bytewords length');
  }
  const bytes = new Uint8Array(s.length / 2);
  for (let i = 0; i < bytes.length; i++) {
    const key = s.slice(i * 2, i * 2 + 2);
    const index = minimalIndex.get(key);
    if (index === undefined) {
      throw new Error(`invalid byteword "${key}"`);
    }
    bytes[i] = index;
  }
  if (bytes.length < 5) {
    throw new Error('bytewords too short for checksum');
  }
  const payload = bytes.slice(0, bytes.length - 4);
  const view = new DataView(bytes.buffer);
  if (crc32(payload) !== view.getUint32(bytes.length - 4)) {
    throw new Error('bytewords checksum mismatch');
  }
  return payload;
}

function cborHead(major: number, value: number): Uint8Array {
  const mt = major << 5;
  if (value < 24) {
    return new Uint8Array([mt | value]);
  }
  if (value < 0x100) {
    return new Uint8Array([mt | 24, value]);
  }
  if (value < 0x10000) {
    return new Uint8Array([mt | 25, value >> 8, value & 0xff]);
  }
  if (value < 0x100000000) {
    return concat(new Uint8Array([mt | 26]), uint32(value));
  }
  throw new Error('cbor value too large');
}

class CborReader {
  private pos = 0;
  constructor(private readonly data: Uint8Array) {}

  private byte(): number {
    if (this.pos >= this.data.length) {
      throw new Error('cbor data ends early');
    }
    return this.data[this.pos++];
  }

  private argument(initial: number): number {
    const ai = initial & 0x1f;
    if (ai < 24) {
      return ai;
    }
    const size = ai === 24 ? 1 : ai === 25 ? 2 : ai === 26 ? 4 : 0;
    if (size === 0) {
      throw new Error('unsupported cbor argument');
    }
    let value = 0;
    for (let i = 0; i < size; i++) {
      value = value * 256 + this.byte();
    }
    return value;
  }

  private head(major: number, name: string): number {
    const b = this.byte();
    if (b >> 5 !== major) {
      throw new Error(`expected cbor ${name}`);
    }
    return this.argument(b);
  }

  uint(): number {
    return this.head(0, 'uint');
  }

  arrayLength(): number {
    return this.head(4, 'array');
  }

  bytes(): Uint8Array {
    const length = this.head(2, 'byte string');
    if (this.pos + length > this.data.length) {
      throw new Error('cbor data ends early');
    }
    const out = this.data.slice(this.pos, this.pos + length);
    this.pos += length;
    return out;
  }
}

/**
 * The `ur:crypto-psbt` frames of a PSBT. A PSBT that fits one fragment gives one frame; a larger
 * one gives the pure sequential parts of BCR-2020-005.
 */
export function encodePsbtFrames(psbt: Uint8Array, maxFragmentLen = 200): string[] {
  const message = concat(cborHead(2, psbt.length), psbt);
  if (message.length <= maxFragmentLen) {
    return [`ur:${urType}/${bytewordsEncode(message)}`];
  }
  const seqLen = Math.ceil(message.length / maxFragmentLen);
  const fragLen = Math.ceil(message.length / seqLen);
  const checksum = crc32(message);
  return Array.from({ length: seqLen }, (_, i) => {
    const fragment = new Uint8Array(fragLen);
    fragment.set(message.slice(i * fragLen, (i + 1) * fragLen));
    const part = concat(
      new Uint8Array([0x85]),
      cborHead(0, i + 1),
      cborHead(0, seqLen),
      cborHead(0, message.length),
      cborHead(0, checksum),
      cborHead(2, fragment.length),
      fragment,
    );
    return `ur:${urType}/${i + 1}-${seqLen}/${bytewordsEncode(part)}`;
  });
}

/** Puts the scanned UR frames back together. With no type it takes any UR type. */
export class UrDecoder {
  /** The UR type of the frames, once a frame came in. */
  type: string | null = null;
  private seqLen: number | null = null;
  private messageLen = 0;
  private checksum = 0;
  private readonly parts = new Map<number, Uint8Array>();
  private single: Uint8Array | null = null;

  constructor(private readonly want: string | null = urType) {}

  get received(): number {
    return this.single ? 1 : this.parts.size;
  }

  get expected(): number | null {
    return this.single ? 1 : this.seqLen;
  }

  get complete(): boolean {
    return this.single !== null || (this.seqLen !== null && this.parts.size === this.seqLen);
  }

  /** Takes one frame. Returns false for a fountain part, which this decoder skips. */
  receive(frame: string): boolean {
    const trimmed = frame.trim();
    const lower = trimmed.toLowerCase();
    if (!lower.startsWith('ur:')) {
      throw new Error('not a ur frame');
    }
    const typeEnd = lower.indexOf('/', 3);
    if (typeEnd === -1) {
      throw new Error('ur frame has no body');
    }
    const type = lower.slice(3, typeEnd);
    if ((this.want !== null && type !== this.want) || (this.type !== null && type !== this.type)) {
      throw new Error(`unexpected ur type "${type}"`);
    }
    this.type = type;
    const body = trimmed.slice(typeEnd + 1);
    const slash = body.indexOf('/');
    if (slash === -1) {
      this.single = bytewordsDecode(body);
      return true;
    }
    const header = body.slice(0, slash);
    const dash = header.indexOf('-');
    if (dash === -1) {
      throw new Error('malformed multipart header');
    }
    const seqNum = Number(header.slice(0, dash));
    const reader = new CborReader(bytewordsDecode(body.slice(slash + 1)));
    if (reader.arrayLength() !== 5) {
      throw new Error('multipart array must have 5 items');
    }
    const part = {
      seqNum: reader.uint(),
      seqLen: reader.uint(),
      messageLen: reader.uint(),
      checksum: reader.uint(),
      fragment: reader.bytes(),
    };
    if (this.seqLen === null) {
      this.seqLen = part.seqLen;
      this.messageLen = part.messageLen;
      this.checksum = part.checksum;
    }
    if (part.seqLen !== this.seqLen || part.messageLen !== this.messageLen || part.checksum !== this.checksum) {
      throw new Error('mismatched multipart frame');
    }
    if (!Number.isInteger(seqNum) || seqNum !== part.seqNum || seqNum < 1) {
      throw new Error('bad sequence number');
    }
    if (seqNum > this.seqLen) {
      return false;
    }
    this.parts.set(seqNum, part.fragment);
    return true;
  }

  /** The PSBT bytes. Throws before the last part or on a bad checksum. */
  result(): Uint8Array {
    return new CborReader(this.message()).bytes();
  }

  /** The assembled CBOR message. Throws before the last part or on a bad checksum. */
  message(): Uint8Array {
    if (this.single) {
      return this.single;
    }
    if (!this.complete || this.seqLen === null) {
      throw new Error('UR not complete');
    }
    const padded = concat(...Array.from({ length: this.seqLen }, (_, i) => this.parts.get(i + 1) as Uint8Array));
    if (padded.length < this.messageLen) {
      throw new Error('assembled message shorter than messageLen');
    }
    const message = padded.slice(0, this.messageLen);
    if (crc32(message) !== this.checksum) {
      throw new Error('checksum mismatch');
    }
    return message;
  }
}
