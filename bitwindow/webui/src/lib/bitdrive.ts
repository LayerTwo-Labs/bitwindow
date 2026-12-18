import { timestampDate } from '@bufbuild/protobuf/wkt';
import type { BitDriveFile } from '@/gen/bitdrive/v1/bitdrive_pb';

export const bitdrivePath = '/bitdrive';

export const maxContentBytes = 1024 * 1024;
export const textSizeError = 'Text size must be less than 1MB';
export const fileSizeError = 'File size must be less than 1MB';

/** "512 B", "12.3 KB" or "1.0 MB". */
export function fileSizeText(bytes: number): string {
  if (bytes < 1024) {
    return `${bytes} B`;
  }
  if (bytes < 1024 * 1024) {
    return `${(bytes / 1024).toFixed(1)} KB`;
  }
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

/** The time that the file was saved, or the time in its metadata. */
export function fileDate(file: BitDriveFile): Date {
  return file.createdAt ? timestampDate(file.createdAt) : new Date(file.timestamp * 1000);
}

/** The files, newest first. */
export function newestFirst(files: BitDriveFile[]): BitDriveFile[] {
  const time = (f: BitDriveFile) => (f.createdAt ? timestampDate(f.createdAt).getTime() : 0);
  return [...files].sort((a, b) => time(b) - time(a));
}

export function filesSubtitle(downloaded: number, pending: number): string {
  return `${downloaded} files downloaded${pending > 0 ? `, ${pending} pending` : ''}`;
}

/** The fee rate in sat/vB, or null if the text is not a whole number of 1 or more. */
export function parseFeeRate(text: string): number | null {
  if (!/^\d+$/.test(text.trim())) {
    return null;
  }
  const rate = Number(text.trim());
  return rate >= 1 ? rate : null;
}

/** The fee rate text after one step up or down. It never goes below 1. */
export function stepFeeRate(text: string, delta: number): string {
  return `${Math.max(1, (parseFeeRate(text) ?? 1) + delta)}`;
}

export function textError(text: string): string | null {
  return new TextEncoder().encode(text).length > maxContentBytes ? textSizeError : null;
}

/** The MIME type that BitWindow gives a picked file. */
export function mimeTypeFor(name: string): string {
  const dot = name.lastIndexOf('.');
  const extension = dot > 0 ? name.slice(dot + 1) : '';
  return extension ? `application/${extension}` : 'application/octet-stream';
}

export type PickedFile = { name: string; bytes: Uint8Array };

/** The bytes of a picked file, or the size error. */
export async function readPickedFile(file: File): Promise<PickedFile | { error: string }> {
  if (file.size > maxContentBytes) {
    return { error: fileSizeError };
  }
  return { name: file.name, bytes: new Uint8Array(await file.arrayBuffer()) };
}

/** The StoreFile fields for the text or the picked file. The file wins. */
export function storeContent(text: string, file: PickedFile | null): { content: Uint8Array; filename: string; mimeType: string } {
  if (file) {
    return { content: file.bytes, filename: file.name, mimeType: mimeTypeFor(file.name) };
  }
  return { content: new TextEncoder().encode(text), filename: 'text.txt', mimeType: 'text/plain' };
}

export function canStore(text: string, file: PickedFile | null, feeRate: string): boolean {
  return ((text !== '' && textError(text) === null) || file !== null) && parseFeeRate(feeRate) !== null;
}
