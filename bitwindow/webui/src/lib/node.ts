import type { BinaryStatusMsg, ChainSync } from '@/gen/orchestrator/v1/orchestrator_pb';
import { groupThousands } from '@/lib/format';

/** A program of the node, with its binary and its name. */
export const nodePrograms = {
  core: { binary: 'bitcoind', label: 'Bitcoin Core', conf: 'bitcoin' },
  enforcer: { binary: 'enforcer', label: 'Enforcer', conf: 'enforcer' },
  bitwindow: { binary: 'bitwindowd', label: 'BitWindow', conf: null },
} as const;

export type NodeProgram = keyof typeof nodePrograms;

/** The state of one program: what answers, what failed, what starts or stops. */
export type Daemon = {
  connected: boolean;
  initializing: boolean;
  stopping: boolean;
  /** Why the program does not answer. */
  connectionError: string;
  startupError: string;
};

/** The daemon state of binary, or of a binary that is not there. */
export function daemonOf(binary: BinaryStatusMsg | undefined): Daemon {
  return {
    connected: binary?.connected ?? false,
    initializing: binary?.initializing ?? false,
    stopping: binary?.stopping ?? false,
    connectionError: binary?.connectionError ?? '',
    startupError: binary?.startupError ?? '',
  };
}

function synced(sync: ChainSync): boolean {
  return sync.blocks >= sync.headers;
}

/** The block that sync is at, such as "Block 902 118", or "Block 12 of 20" while it syncs. */
export function blockProgress(sync: ChainSync): string {
  const block = `Block ${groupThousands(sync.blocks)}`;
  return synced(sync) ? block : `${block} of ${groupThousands(sync.headers)}`;
}

/** The state of one program as a line, such as "Synced · block 902 118". */
export function daemonLine(daemon: Daemon, sync: ChainSync | undefined): string {
  if (daemon.connectionError) {
    return daemon.connectionError;
  }
  if (!daemon.connected) {
    return daemon.startupError || (daemon.initializing ? 'Starting' : 'Not running');
  }
  if (!sync || sync.blocks <= 0) {
    return 'Connected';
  }
  return synced(sync) ? `Synced · ${blockProgress(sync).toLowerCase()}` : blockProgress(sync);
}

export type DaemonStatusIcon = 'arrowDown' | 'clock' | 'circleAlert' | 'circleCheck' | 'circle';

/** The state of a program as an icon, a word, and the details after it. */
export function daemonStatus(
  daemon: Daemon,
  sync: ChainSync | undefined,
  { remote = false, downloading = false }: { remote?: boolean; downloading?: boolean } = {},
): { icon: DaemonStatusIcon; state: string; details: string[] } {
  const failed = daemon.connectionError !== '' && !remote;
  const [icon, state]: [DaemonStatusIcon, string] = downloading
    ? ['arrowDown', 'Downloading']
    : daemon.stopping
      ? ['clock', 'Stopping']
      : failed
        ? ['circleAlert', 'Not connected']
        : daemon.connected && !sync
          ? ['circleCheck', 'Connected']
          : daemon.connected && sync && synced(sync)
            ? ['circleCheck', 'Synced']
            : daemon.connected
              ? ['clock', 'Syncing']
              : daemon.initializing
                ? ['clock', 'Starting']
                : ['circle', 'Not running'];
  const details = [
    ...(remote ? ['Remote'] : []),
    ...(daemon.connected && sync && sync.blocks > 0 ? [blockProgress(sync)] : []),
  ];
  return { icon, state, details };
}

/** The message of a program under its state: why it failed or how it starts. */
export function daemonMessage(daemon: Daemon): string {
  return (daemon.connectionError || daemon.startupError).trim();
}
