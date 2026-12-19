'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useEffect, useRef, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { CopyValue, Tabs } from '@/components/explorer-parts';
import { errorText } from '@/components/l1-overview';
import { Button, DetailGroup, DetailLine, InlineError } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { type BinaryStatusMsg, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { formatDateTime } from '@/lib/format';
import { useClient } from '@/lib/rpc';
import {
  binaryTypeOf,
  chainLayerText,
  chainTitle,
  type DownloadProgress,
  downloadFraction,
  downloadProgressText,
  madeByLayerTwoLabs,
  progressPercent,
  shortHash,
} from '@/lib/sidechains';

export type NodeActionKind = 'start' | 'stop' | 'download' | 'update';

/** The query key of the version that a binary prints. */
export const binaryVersionKey = (name: string) => ['binaryVersion', name];

/** A label, a slim progress bar and its percent. */
export function DownloadBar({ label, progress }: { label: string; progress: DownloadProgress }) {
  return (
    <div className="flex items-center gap-2 text-[12px] text-ink-2" title={downloadProgressText(progress)}>
      <span>{label}</span>
      <span className="h-[6px] w-16 overflow-hidden rounded-full bg-sunken">
        <span className="block h-full bg-accent" style={{ width: `${downloadFraction(progress) * 100}%` }} />
      </span>
      <span className="w-8 text-right">{progressPercent(progress.mbDownloaded, progress.mbTotal > 0 ? progress.mbTotal : 0)}</span>
    </div>
  );
}

const updateTimeoutMs = 15 * 60 * 1000;

/** Starts, stops, downloads or updates the node of a sidechain with the wallet password. */
export function NodeDialog({
  binary,
  kind,
  downloads,
  onClose,
}: {
  binary: BinaryStatusMsg;
  kind: NodeActionKind;
  downloads: Map<number, DownloadProgress>;
  onClose: () => void;
}) {
  const orchestrator = useClient(OrchestratorService);
  const queryClient = useQueryClient();
  const walletPassword = useWalletPassword('node-password', true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [update, setUpdate] = useState<{
    restart: boolean;
    options: { headers?: Record<string, string> };
    seen: boolean;
    timedOut: boolean;
  } | null>(null);
  const startedAt = useRef(binary.downloadedTimestampUnix);
  const name = chainTitle(binary);
  const untrusted = kind === 'download' && !madeByLayerTwoLabs(binary.name);
  const type = binaryTypeOf(binary.name);
  const progress = type !== null ? downloads.get(type) : undefined;
  const titles: Record<NodeActionKind, string> = {
    start: `Start ${name}`,
    stop: `Stop ${name}`,
    download: untrusted ? `Download ${name}?` : `Download ${name}`,
    update: `Update ${name}`,
  };
  const buttons: Record<NodeActionKind, string> = {
    start: 'Start',
    stop: 'Stop',
    download: untrusted ? 'Download anyway' : 'Download',
    update: 'Update',
  };

  const seen = update?.seen === true || progress !== undefined;
  const finished =
    update !== null && progress === undefined && (seen || binary.downloadedTimestampUnix !== startedAt.current || update.timedOut);
  useEffect(() => {
    if (update && progress && !update.seen) {
      setUpdate({ ...update, seen: true });
    }
  }, [update, progress]);
  const updating = update !== null;
  useEffect(() => {
    if (!updating) {
      return;
    }
    const timer = setTimeout(() => setUpdate((u) => (u ? { ...u, timedOut: true } : u)), updateTimeoutMs);
    return () => clearTimeout(timer);
  }, [updating]);
  useEffect(() => {
    if (!update || !finished) {
      return;
    }
    const restart = update.restart;
    const options = update.options;
    setUpdate(null);
    void queryClient.invalidateQueries({ queryKey: binaryVersionKey(binary.name) });
    if (!restart) {
      onClose();
      return;
    }
    orchestrator
      .startBinary({ name: binary.name }, options)
      .then(onClose)
      .catch((err) => {
        setError(`Could not update ${name}: ${errorText(err)}`);
        setBusy(false);
      });
  }, [update, finished, orchestrator, queryClient, binary.name, name, onClose]);

  const submit = async () => {
    const options = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      if (kind === 'stop') {
        await orchestrator.stopBinary({ name: binary.name }, options);
      } else if (kind === 'start') {
        await orchestrator.startBinary({ name: binary.name }, options);
      } else if (kind === 'download') {
        await orchestrator.downloadBinary({ name: binary.name }, options);
      } else {
        const restart = binary.running || binary.connected || binary.windowOpen;
        if (restart) {
          await orchestrator.stopBinary({ name: binary.name }, options);
        }
        startedAt.current = binary.downloadedTimestampUnix;
        await orchestrator.downloadBinary({ name: binary.name, force: true }, options);
        setUpdate({ restart, options, seen: false, timedOut: false });
        return;
      }
      onClose();
    } catch (err) {
      setError(kind === 'update' ? `Could not update ${name}: ${errorText(err)}` : errorText(err));
      setBusy(false);
    }
  };

  return (
    <Dialog title={titles[kind]} onClose={onClose} onSubmit={() => void submit()} closable={!busy} className="w-[420px]">
      {untrusted && (
        <p className="text-[13px] text-ink-2">
          This sidechain was not developed by Layer Two Labs, has not been audited for security issues, and can introduce
          dangerous code at any time. Run this sidechain at your own risk.
        </p>
      )}
      {update ? (
        progress ? (
          <DownloadBar label="Updating" progress={progress} />
        ) : (
          <div className="text-[13px] text-ink-2">Updating</div>
        )
      ) : (
        walletPassword.field
      )}
      <InlineError>{error}</InlineError>
      <Button type="submit" variant={untrusted ? 'danger' : 'primary'} busy={busy} className="w-full">
        {buttons[kind]}
      </Button>
    </Dialog>
  );
}

function FieldRow({ label, value, copy = false }: { label: string; value: string; copy?: boolean }) {
  return (
    <DetailLine
      label={<span className="inline-block w-[112px] sm:w-[150px]">{label}</span>}
      value={copy ? <CopyValue text={value} value={value} className="w-full text-right break-all whitespace-normal" /> : value}
      title={value}
    />
  );
}

function HashVerification({ sha256 }: { sha256: string }) {
  if (sha256 === '') {
    return <div className="text-[12px] text-ink-2">No hash data available (re-download to verify)</div>;
  }
  return (
    <DetailGroup title="HASH VERIFICATION">
      <DetailLine label="Local SHA256" value={<span className="font-mono">{shortHash(sha256)}</span>} title={sha256} />
      <div className="text-[12px] text-ink-2">Not compared — one of the two hashes is missing.</div>
    </DetailGroup>
  );
}

const timeText = (unix: bigint) => (unix > 0n ? formatDateTime(new Date(Number(unix) * 1000)) : 'N/A');

/** The version, release dates, hash and paths of the node of a sidechain. */
export function NodeSettingsDialog({
  binary,
  progress,
  onUpdate,
  onClose,
}: {
  binary: BinaryStatusMsg;
  progress: DownloadProgress | undefined;
  onUpdate: () => void;
  onClose: () => void;
}) {
  const orchestrator = useClient(OrchestratorService);
  const version = useQuery({
    queryKey: binaryVersionKey(binary.name),
    queryFn: () => orchestrator.getBinaryVersion({ name: binary.name, forceBackend: binary.chainLayer === 2 }),
    enabled: binary.downloaded,
  });
  let versionText = 'Loading...';
  if (!binary.downloaded) {
    versionText = binary.version;
  } else if (version.error) {
    versionText = `Error: ${errorText(version.error)}`;
  } else if (version.data) {
    versionText = version.data.isTestBuild ? 'Test Sidechain' : version.data.version || binary.version;
  }
  const binaryPath = version.data?.binaryPath || binary.binaryPath || 'N/A';

  return (
    <Dialog
      title={chainTitle(binary)}
      subtitle={`${chainLayerText(binary.chainLayer)} · 127.0.0.1:${binary.port} · version ${versionText}`}
      className="w-[640px]"
      onClose={onClose}
      onSubmit={onClose}
    >
      <Tabs
        tabs={[
          {
            label: 'Overview',
            content: (
              <div className="flex flex-col gap-4">
                <DetailGroup>
                  <FieldRow label="Version" value={versionText} />
                  {binary.repoUrl && <FieldRow label="Repository" value={binary.repoUrl} copy />}
                  <FieldRow label="Latest release at" value={timeText(binary.remoteTimestampUnix)} />
                  <FieldRow label="Installed at" value={timeText(binary.downloadedTimestampUnix)} />
                </DetailGroup>
                <HashVerification sha256={binary.sha256} />
              </div>
            ),
          },
          {
            label: 'Paths',
            content: (
              <DetailGroup>
                <FieldRow label="Binary asset path" value={binaryPath} copy />
              </DetailGroup>
            ),
          },
        ]}
      />
      {(binary.updateAvailable || progress) && (
        <Button className="w-full" disabled={progress !== undefined} onClick={onUpdate}>
          {progress ? 'Updating' : 'Update'}
        </Button>
      )}
    </Dialog>
  );
}
