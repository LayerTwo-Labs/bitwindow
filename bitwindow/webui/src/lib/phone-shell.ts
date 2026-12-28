import type { BinaryStatusMsg } from '@/gen/orchestrator/v1/orchestrator_pb';
import { type DownloadProgress, nodeStatus, progressPercent } from '@/lib/sidechains';

/** The trailing action of a sidechain row in the chain sheet. */
export type ChainRowAction = 'download' | 'start' | null;

/** The subtitle and the trailing action of a row under "Other sidechains". */
export function otherChainRow(
  binary: BinaryStatusMsg,
  download?: DownloadProgress,
): { detail: string; action: ChainRowAction } {
  if (download && !binary.downloaded) {
    const percent = progressPercent(download.mbDownloaded, download.mbTotal).replace('%', ' %');
    return { detail: `Slot ${binary.slot} · Downloading ${percent}`, action: null };
  }
  const detail = `Slot ${binary.slot} · ${nodeStatus(binary, undefined, download).label}`;
  if (download || binary.stopping || binary.initializing || binary.unavailable) {
    return { detail, action: null };
  }
  if (!binary.downloaded) {
    return { detail, action: binary.downloadable ? 'download' : null };
  }
  return { detail, action: binary.running || binary.connected ? null : 'start' };
}
