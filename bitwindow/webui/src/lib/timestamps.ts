import { type Timestamp, timestampDate } from '@bufbuild/protobuf/wkt';
import type { FileTimestamp } from '@/gen/misc/v1/misc_pb';
import { formatTime } from '@/lib/format';
import type { Tone } from '@/lib/l1';

export const timestampsPath = '/timestamps';
export const timestampFilePath = `${timestampsPath}?create=1`;

export const maxFileSizeBytes = 1024 * 1024;
export const fileTooLarge = 'File too large. Maximum size: 1MB';

/** "12.3 KB" or "1.02 MB". */
export function fileSizeText(bytes: number): string {
  const kb = bytes / 1024;
  if (kb < 1024) {
    return `${kb.toFixed(1)} KB`;
  }
  return `${(kb / 1024).toFixed(2)} MB`;
}

/** The status in the table, such as "Confirmed (3)". */
export function statusLabel(timestamp: FileTimestamp): string {
  const n = timestamp.confirmations;
  switch (timestamp.status) {
    case 'pending':
      return 'Pending';
    case 'confirming':
      return `Confirming (${n})`;
    case 'confirmed':
      return n > 0 ? `Confirmed (${n})` : 'Confirmed';
    case 'failed':
      return 'Failed';
    default:
      return timestamp.status;
  }
}

export function statusTone(status: string): Tone {
  switch (status) {
    case 'pending':
      return 'warning';
    case 'confirming':
      return 'info';
    case 'confirmed':
      return 'success';
    case 'failed':
      return 'error';
    default:
      return 'neutral';
  }
}

/** True while the timestamp waits for its block. */
export function awaitsBlock(timestamp: FileTimestamp): boolean {
  return timestamp.status === 'pending' || timestamp.status === 'confirming';
}

/** The first and last 10 characters of a long hash. */
export function shortHash(hash: string): string {
  return hash.length <= 20 ? hash : `${hash.slice(0, 10)}...${hash.slice(-10)}`;
}

/** The local block time, or "-" before the timestamp confirms. */
export function confirmedAtText(confirmedAt: Timestamp | undefined): string {
  return confirmedAt ? formatTime(timestampDate(confirmedAt)) : '-';
}

export function showsConfirmations(timestamp: FileTimestamp): boolean {
  return timestamp.status === 'confirming' || timestamp.status === 'confirmed';
}

/** The bytes of a picked file, or the size error. */
export async function readPickedFile(file: File): Promise<{ bytes: Uint8Array } | { error: string }> {
  if (file.size > maxFileSizeBytes) {
    return { error: fileTooLarge };
  }
  return { bytes: new Uint8Array(await file.arrayBuffer()) };
}
