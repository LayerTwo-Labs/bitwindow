import { ConvertFormat, type ConvertResponse } from '@/gen/utils/v1/utils_pb';



export const converterFormats: { value: ConvertFormat; label: string }[] = [
  { value: ConvertFormat.AUTO, label: 'Auto-detect' },
  { value: ConvertFormat.HEX, label: 'Hex' },
  { value: ConvertFormat.BASE64, label: 'Base64' },
  { value: ConvertFormat.BASE58, label: 'Base58' },
  { value: ConvertFormat.BASE58CHECK, label: 'Base58Check' },
  { value: ConvertFormat.BECH32, label: 'Bech32 / Bech32m' },
  { value: ConvertFormat.ASCII, label: 'ASCII' },
  { value: ConvertFormat.WIF, label: 'WIF private key' },
  { value: ConvertFormat.PASSPHRASE, label: 'Brainwallet passphrase' },
];

export function formatLabel(format: ConvertFormat): string {
  return converterFormats.find((f) => f.value === format)?.label ?? '';
}

export type ConverterRow = { label: string; value: string };

/** What the converter shows for one input. */
export type ConverterResult = { detected: ConvertFormat; error: string | null; groups: { title: string; rows: ConverterRow[] }[] };

export const emptyResult: ConverterResult = { detected: ConvertFormat.ASCII, error: null, groups: [] };

/** The non-empty row groups of a bitwindowd answer. */
export function converterResult(res: ConvertResponse): ConverterResult {
  const rows = (list: { label: string; value: string }[]) => list.map((r) => ({ label: r.label, value: r.value }));
  return {
    detected: res.detected,
    error: res.error || null,
    groups: [
      { title: 'Encodings', rows: rows(res.encodings) },
      { title: 'Hashes', rows: rows(res.hashes) },
      { title: 'Keys & Addresses', rows: rows(res.keys) },
    ].filter((g) => g.rows.length > 0),
  };
}
