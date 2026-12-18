import { describe, expect, it } from 'vitest';
import { base58CheckDecode } from '@/lib/descriptor';
import { UrDecoder } from '@/lib/ur';
import { parseKeyText, parseUrKeyMessage, pickKeyForScriptType, scanKeyFrame } from '@/lib/ur-key';
import { tpubA, tpubB } from './descriptor-keys';

function head(major: number, value: number): number[] {
  if (value < 24) {
    return [(major << 5) | value];
  }
  if (value < 256) {
    return [(major << 5) | 24, value];
  }
  if (value < 65536) {
    return [(major << 5) | 25, value >> 8, value & 0xff];
  }
  return [(major << 5) | 26, (value >>> 24) & 0xff, (value >>> 16) & 0xff, (value >>> 8) & 0xff, value & 0xff];
}

const bytes = (b: Uint8Array) => [...head(2, b.length), ...b];
const tag = (t: number, inner: number[]) => [...head(6, t), ...inner];
const map = (entries: [number, number[]][]) => [...head(5, entries.length), ...entries.flatMap(([k, v]) => [...head(0, k), ...v])];
const yes = [0xf5];

/** A crypto-hdkey of tpubA at m/48'/1'/0'/2' with master fingerprint 0xd34db33f. */
function hdkey(): number[] {
  const payload = base58CheckDecode(tpubA) as Uint8Array;
  const path = [48, 1, 0, 2].flatMap((i) => [...head(0, i), ...yes]);
  return tag(
    303,
    map([
      [3, bytes(payload.slice(45, 78))],
      [4, bytes(payload.slice(13, 45))],
      [5, tag(305, map([[2, head(0, 1)]]))],
      [
        6,
        tag(
          304,
          map([
            [1, [...head(4, 8), ...path]],
            [2, head(0, 0xd34db33f)],
            [3, head(0, payload[4])],
          ]),
        ),
      ],
      [8, head(0, new DataView(payload.buffer).getUint32(5))],
    ]),
  );
}

describe('parseUrKeyMessage', () => {
  it('rebuilds the tpub, fingerprint and origin of a crypto-hdkey', () => {
    const payload = base58CheckDecode(tpubA) as Uint8Array;
    // Child number comes from the path, so only a key whose own child is 2' rebuilds byte for byte.
    const keys = parseUrKeyMessage(new Uint8Array(tag(401, hdkey())));
    expect(keys).toHaveLength(1);
    expect(keys[0]).toMatchObject({ fingerprint: 'd34db33f', originPath: "48'/1'/0'/2'", scriptTag: 401 });
    const got = base58CheckDecode(keys[0].xpub) as Uint8Array;
    expect(got.slice(13)).toEqual(payload.slice(13));
    expect(new DataView(got.buffer).getUint32(0)).toBe(0x043587cf);
  });

  it('refuses a private hdkey', () => {
    const priv = hdkey();
    const at = priv.indexOf(0xa5);
    const withPrivate = [...priv.slice(0, at), 0xa6, ...head(0, 2), ...yes, ...priv.slice(at + 1)];
    expect(parseUrKeyMessage(new Uint8Array(withPrivate))).toEqual([]);
  });

  it('reads a bytes message that holds a key text', () => {
    const text = new TextEncoder().encode(`[d34db33f/48'/1'/0'/2']${tpubB}`);
    expect(parseUrKeyMessage(new Uint8Array(bytes(text)))).toEqual([{ xpub: tpubB, fingerprint: 'd34db33f', originPath: "48'/1'/0'/2'" }]);
  });
});

describe('key text', () => {
  it('reads a bare key and a key expression, and nothing else', () => {
    expect(parseKeyText(tpubA)).toEqual([{ xpub: tpubA }]);
    expect(parseKeyText(`[D34DB33F]${tpubA}`)).toEqual([{ xpub: tpubA, fingerprint: 'd34db33f', originPath: undefined }]);
    expect(parseKeyText('hello')).toEqual([]);
  });

  it('picks the key whose script fits, else the first', () => {
    const keys = [
      { xpub: 'a', scriptTag: 404 },
      { xpub: 'b', scriptTag: 401 },
    ];
    expect(pickKeyForScriptType(keys, 'wsh')?.xpub).toBe('b');
    expect(pickKeyForScriptType(keys, 'tr')?.xpub).toBe('a');
    expect(pickKeyForScriptType([], 'wsh')).toBeNull();
  });
});

describe('scanKeyFrame', () => {
  it('takes a plain key QR at once', () => {
    expect(scanKeyFrame(new UrDecoder(null), tpubA, 'wsh').done?.xpub).toBe(tpubA);
    expect(scanKeyFrame(new UrDecoder(null), 'hello', 'wsh').note).toBe('That QR code holds no extended public key');
  });

  it('turns away a transaction QR', () => {
    const step = scanKeyFrame(new UrDecoder(null), 'ur:crypto-psbt/hdcxlkahssqzwfvslofzoxwkrewngotktbmwjkwdcmnefsaaehrlolkskncnktlbaypkvoonhknt', 'wsh');
    expect(step.note).toBe('That QR code holds a transaction, not a key');
  });
});
