import { create } from '@bufbuild/protobuf';
import { Code, ConnectError } from '@connectrpc/connect';
import { describe, expect, it, vi } from 'vitest';
import { scanFrame } from '@/components/ur-scanner';
import { DecodeTransactionResponseSchema } from '@/gen/walletmanager/v1/walletmanager_pb';
import {
  base64ToBytes,
  broadcastSignedPsbt,
  bytesToBase64,
  compactPsbt,
  isBase64Psbt,
  type PsbtWallet,
  psbtFileText,
  reviewRows,
  SignedPsbtError,
} from '@/lib/psbt';
import { tickerForNetwork } from '@/lib/ticker';
import { bytewordsDecode, bytewordsEncode, encodePsbtFrames, UrDecoder } from '@/lib/ur';

const hex = (text: string) => Uint8Array.from(text.match(/../g) ?? [], (b) => Number.parseInt(b, 16));

const psbtHex =
  '70736274ff01009a020000000258e87a21b56daf0c23be8e7070456c336f7cbaa5c8757924f5' +
  '45887bb2abdd750000000000ffffffff838d0427d0ec650a68aa46bb0b098aea4422c071b2ca7' +
  '8352a077959d07cea1d0100000000ffffffff0270aaf00800000000160014d85c2b71d0060b09' +
  'c9886aeb815e50991dda124d00e1f5050000000016001400aea9a2e5f0f876a588df5546e8742d' +
  '1d87008f000000000000000000';

const singlePart =
  'ur:crypto-psbt/hdosjojkidjyzmadaenyaoaeaeaeaohdvsknclrejnpebncnrnmnjojofejzeojlke' +
  'rdonspkpkkdkykfelokgprpyutkpaeaeaeaeaezmzmzmzmlslgaaditiwpihbkispkfgrkbdaslewdfyc' +
  'prtjsprsgksecdratkkhktikewdcaadaeaeaeaezmzmzmzmaojopkwtayaeaeaeaecmaebbtphhdnjsti' +
  'ambdassoloimwmlyhygdnlcatnbggtaevyykahaeaeaeaecmaebbaeplptoevwwtyakoonlourgofgvsj' +
  'ydpcaltaemyaeaeaeaeaeaeaeaeaebkgdcarh';

const bcUrBodies = [
  'lpadascfadaxcywenbpljkhdcahkadaemejtswhhylkepmykhhtsytsnoyoyaxaedsuttydmmhhpktpmsrjtdkgslpgh',
  'lpaoascfadaxcywenbpljkhdcagwdpfnsboxgwlbaawzuefywkdplrsrjynbvygabwjldapfcsgmghhkhstlrdcxaefz',
  'lpaxascfadaxcywenbpljkhdcahelbknlkuejnbadmssfhfrdpsbiegecpasvssovlgeykssjykklronvsjksopdzmol',
  'lpaaascfadaxcywenbpljkhdcasotkhemthydawydtaxneurlkosgwcekonertkbrlwmplssjtammdplolsbrdzcrtas',
  'lpahascfadaxcywenbpljkhdcatbbdfmssrkzmcwnezelennjpfzbgmuktrhtejscktelgfpdlrkfyfwdajldejokbwf',
  'lpamascfadaxcywenbpljkhdcackjlhkhybssklbwefectpfnbbectrljectpavyrolkzczcpkmwidmwoxkilghdsowp',
  'lpatascfadaxcywenbpljkhdcavszmwnjkwtclrtvaynhpahrtoxmwvwatmedibkaegdosftvandiodagdhthtrlnnhy',
  'lpayascfadaxcywenbpljkhdcadmsponkkbbhgsoltjntegepmttmoonftnbuoiyrehfrtsabzsttorodklubbuyaetk',
  'lpasascfadaxcywenbpljkhdcajskecpmdckihdyhphfotjojtfmlnwmadspaxrkytbztpbauotbgtgtaeaevtgavtny',
];

function pattern(length: number, step: number): Uint8Array {
  return Uint8Array.from({ length }, (_, i) => (i * step + 7) & 0xff);
}

describe('UR crypto-psbt', () => {
  it('encodes the BCR-2020-006 vector in one frame', () => {
    expect(encodePsbtFrames(hex(psbtHex), 10000)).toEqual([singlePart]);
  });

  it('decodes one frame to the same bytes', () => {
    const decoder = new UrDecoder();
    expect(decoder.receive(singlePart.toUpperCase())).toBe(true);
    expect(decoder.complete).toBe(true);
    expect(decoder.result()).toEqual(hex(psbtHex));
  });

  it('splits a large PSBT into equal parts and joins them in any order', () => {
    const big = pattern(4000, 31);
    const frames = encodePsbtFrames(big, 200);
    expect(frames.length).toBeGreaterThan(1);
    for (const frame of frames) {
      expect(frame).toMatch(/^ur:crypto-psbt\/\d+-\d+\//);
    }
    const lengths = new Set(frames.map((f) => bytewordsDecode(f.split('/').at(-1) ?? '').length));
    expect(lengths.size).toBe(1);

    const decoder = new UrDecoder();
    for (const frame of [...frames].reverse()) {
      expect(decoder.complete).toBe(false);
      decoder.receive(frame);
    }
    expect(decoder.expected).toBe(frames.length);
    expect(decoder.received).toBe(frames.length);
    expect(decoder.result()).toEqual(big);
  });

  it('reads the bc-ur reference parts', () => {
    const decoder = new UrDecoder();
    bcUrBodies.forEach((body, i) => {
      expect(decoder.receive(`ur:crypto-psbt/${i + 1}-9/${body}`)).toBe(true);
    });
    expect(decoder.complete).toBe(true);
    expect(decoder.received).toBe(9);
  });

  it('skips a fountain part and refuses a bad frame', () => {
    const frames = encodePsbtFrames(pattern(1000, 7), 200);
    const decoder = new UrDecoder();
    decoder.receive(frames[0]);
    const parts = frames.length;
    const fountain = `ur:crypto-psbt/${parts + 1}-${parts}/${frames[0].split('/').at(-1)}`;
    expect(() => decoder.receive(fountain)).toThrow('bad sequence number');
    expect(() => new UrDecoder().receive('ur:bytes/deadbeef')).toThrow('unexpected ur type "bytes"');
    expect(() => new UrDecoder().receive('hello')).toThrow('not a ur frame');
    expect(() => decoder.result()).toThrow('UR not complete');
  });

  it('round-trips bytewords with the checksum', () => {
    const data = new Uint8Array([0, 1, 2, 127, 128, 255]);
    expect(bytewordsDecode(bytewordsEncode(data))).toEqual(data);
    expect(() => bytewordsDecode(`${bytewordsEncode(data).slice(0, -2)}ae`)).toThrow();
  });
});

describe('scanFrame', () => {
  it('collects the parts and gives the base64 PSBT', () => {
    const psbt = pattern(900, 13);
    const frames = encodePsbtFrames(psbt, 200);
    let step = scanFrame(new UrDecoder(), 'https://example.com');
    expect(step).toMatchObject({ done: null, note: null });
    for (const frame of frames) {
      step = scanFrame(step.decoder, frame);
    }
    expect(step.done).toBe(bytesToBase64(psbt));
  });

  it('starts again on a frame of another PSBT', () => {
    const first = encodePsbtFrames(pattern(900, 13), 200);
    const second = encodePsbtFrames(pattern(700, 3), 200);
    const step = scanFrame(scanFrame(new UrDecoder(), first[0]).decoder, second[0]);
    expect(step.note).toBe('Different PSBT detected, restarting');
    expect(step.decoder.received).toBe(1);
    expect(step.decoder.expected).toBe(second.length);
  });
});

describe('psbt text', () => {
  const psbt = hex(psbtHex);
  const base64 = bytesToBase64(psbt);

  it('accepts only base64 with the PSBT magic', () => {
    expect(isBase64Psbt(base64)).toBe(true);
    expect(isBase64Psbt(btoa('hello world'))).toBe(false);
    expect(isBase64Psbt(`${base64}!`)).toBe(false);
    expect(isBase64Psbt('')).toBe(false);
    expect(compactPsbt(` ${base64.slice(0, 10)}\n${base64.slice(10)} `)).toBe(base64);
    expect(base64ToBytes(base64)).toEqual(psbt);
  });

  it('reads a binary file and a text file', () => {
    expect(psbtFileText(psbt)).toBe(base64);
    expect(psbtFileText(new TextEncoder().encode(`${base64}\n`))).toBe(base64);
    expect(() => psbtFileText(new Uint8Array([0xff, 0xfe, 0x00]))).toThrow();
  });

  it('lists what the PSBT pays', () => {
    const decoded = create(DecodeTransactionResponseSchema, {
      inputs: [{}, {}],
      outputs: [
        { valueSats: 50_000_000n, address: 'bcrt1qpay' },
        { valueSats: 1_000n, address: '', isChange: false },
        { valueSats: 25_000_000n, address: 'bcrt1qchange', isChange: true },
      ],
      feeSats: 423n,
      hasFee: true,
      vsizeVbytes: 141,
      feeRateSatVb: 3,
      signedInputs: 1,
    });
    expect(reviewRows(decoded, tickerForNetwork('regtest'))).toEqual([
      { label: 'Pays', value: '0.5000,0000 ECX to bcrt1qpay' },
      { label: 'Pays', value: '0.0000,1000 ECX to an unknown script' },
      { label: 'Change', value: '0.2500,0000 ECX to bcrt1qchange' },
      { label: 'Fee', value: '0.0000,0423 ECX' },
      { label: 'Fee rate', value: '3.00 szat/vB' },
      { label: 'Signed inputs', value: '1 of 2' },
    ]);
    const unknown = create(DecodeTransactionResponseSchema, { inputs: [{}], hasFee: false });
    expect(reviewRows(unknown, tickerForNetwork('regtest')).slice(-3)).toEqual([
      { label: 'Fee', value: 'Unknown' },
      { label: 'Fee rate', value: 'Unknown' },
      { label: 'Signed inputs', value: '0 of 1' },
    ]);
  });
});

describe('broadcastSignedPsbt', () => {
  function wallet(fail?: 'combine' | 'finalize' | 'broadcast'): PsbtWallet & { calls: string[] } {
    const calls: string[] = [];
    const refuse = (step: string) => {
      if (fail === step) {
        throw new ConnectError('refused', step === 'broadcast' ? Code.Internal : Code.InvalidArgument);
      }
    };
    return {
      calls,
      combinePsbt: vi.fn(async (req) => {
        calls.push(`combine ${req.psbtBase64.join(',')}`);
        refuse('combine');
        return { psbtBase64: 'combined' };
      }),
      finalizePsbt: vi.fn(async (req) => {
        calls.push(`finalize ${req.psbtBase64}`);
        refuse('finalize');
        return { rawTxHex: 'beef' };
      }),
      broadcastTransaction: vi.fn(async (req) => {
        calls.push(`broadcast ${req.walletId} ${req.txHex}`);
        refuse('broadcast');
        return { txid: 'f'.repeat(64) };
      }),
    };
  }
  const input = { walletId: 'w1', unsigned: 'u', signed: 's' };

  it('combines, finalizes and broadcasts with the password', async () => {
    const w = wallet();
    const options = { headers: { 'X-Wallet-Password': 'cA==' } };
    expect(await broadcastSignedPsbt(w, input, options)).toBe('f'.repeat(64));
    expect(w.calls).toEqual(['combine u,s', 'finalize combined', 'broadcast w1 beef']);
    expect(w.combinePsbt).toHaveBeenCalledWith(expect.anything(), options);
  });

  it('names a PSBT of another transaction and a missing signature', async () => {
    await expect(broadcastSignedPsbt(wallet('combine'), input, {})).rejects.toEqual(
      new SignedPsbtError('This PSBT is for another transaction'),
    );
    await expect(broadcastSignedPsbt(wallet('finalize'), input, {})).rejects.toEqual(
      new SignedPsbtError('The signer did not sign every input'),
    );
    await expect(broadcastSignedPsbt(wallet('broadcast'), input, {})).rejects.toBeInstanceOf(ConnectError);
  });
});
