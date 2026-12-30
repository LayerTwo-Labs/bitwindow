'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useEffect, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { copyErrorToast, copyIcon, copyLabel, useCopy } from '@/components/modern/copy';
import { Panel } from '@/components/modern/page';
import { Button, FormError, GroupTitle, Note, Row, ValueRow } from '@/components/modern/parts';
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

const untrustedText =
  'This sidechain was not developed by Layer Two Labs, has not been audited for security issues, and can introduce dangerous code at any time. Run this sidechain at your own risk.';

/** Starts, stops, downloads or updates the node of a sidechain. */
export function NodeActionPanel({
  binary,
  kind,
  downloads,
  onClose,
  onBack,
}: {
  binary: BinaryStatusMsg;
  kind: NodeActionKind;
  downloads: Map<number, DownloadProgress>;
  onClose: () => void;
  onBack?: () => void;
}) {
  const orchestrator = useClient(OrchestratorService);
  const queryClient = useQueryClient();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [update, setUpdate] = useState<{
    restart: boolean;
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
    download: untrusted ? 'Download Anyway' : 'Download',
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
    setUpdate(null);
    void queryClient.invalidateQueries({ queryKey: binaryVersionKey(binary.name) });
    if (!restart) {
      onClose();
      return;
    }
    orchestrator
      .startBinary({ name: binary.name, forceBackend: binary.chainLayer === 2 })
      .then(onClose)
      .catch((err) => {
        setError(`Could not update ${name}: ${errorText(err)}`);
        setBusy(false);
      });
  }, [update, finished, orchestrator, queryClient, binary.name, binary.chainLayer, name, onClose]);

  const submit = async () => {
    setBusy(true);
    setError(null);
    try {
      if (kind === 'stop') {
        await orchestrator.stopBinary({ name: binary.name });
      } else if (kind === 'start') {
        await orchestrator.startBinary({ name: binary.name, forceBackend: binary.chainLayer === 2 });
      } else if (kind === 'download') {
        await orchestrator.downloadBinary({ name: binary.name });
      } else {
        const restart = binary.running || binary.connected || binary.windowOpen;
        if (restart) {
          await orchestrator.stopBinary({ name: binary.name });
        }
        startedAt.current = binary.downloadedTimestampUnix;
        await orchestrator.downloadBinary({ name: binary.name, force: true });
        setUpdate({ restart, seen: false, timedOut: false });
        return;
      }
      onClose();
    } catch (err) {
      setError(kind === 'update' ? `Could not update ${name}: ${errorText(err)}` : errorText(err));
      setBusy(false);
    }
  };

  return (
    <Panel
      title={titles[kind]}
      onClose={onClose}
      onBack={onBack}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <Button
            label={buttons[kind]}
            destructive={untrusted}
            loading={busy}
            loadingLabel={update ? 'Updating' : undefined}
            onClick={() => void submit()}
          />
        </>
      }
    >
      {untrusted && <div className="text-[16px] leading-[1.25]">{untrustedText}</div>}
      {update && progress && (
        <Note>
          <span className="inline-flex">
            <DownloadBar label="Updating" progress={progress} />
          </span>
        </Note>
      )}
    </Panel>
  );
}

/** A row that copies its value. */
function CopyRow({ title, value }: { title: string; value: string }) {
  const { copy, copied } = useCopy(copyErrorToast);
  return (
    <Row
      icon={copyIcon(copied === value, 'iconCopy')}
      title={title}
      subtitle={<span className="break-all">{value}</span>}
      subtitleLines={6}
      trailing={null}
      label={copyLabel(copied === value, `Copy ${title}`)}
      onClick={() => copy(value)}
    />
  );
}

const timeText = (unix: bigint) => (unix > 0n ? formatDateTime(new Date(Number(unix) * 1000)) : 'N/A');

/** The version, release dates, paths and hash of the node of a sidechain. */
export function NodeSettingsPanel({
  binary,
  progress,
  onUpdate,
  onClose,
  onBack,
}: {
  binary: BinaryStatusMsg;
  progress: DownloadProgress | undefined;
  onUpdate: () => void;
  onClose: () => void;
  onBack?: () => void;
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
  const updating = progress !== undefined;

  return (
    <Panel
      title={chainTitle(binary)}
      onClose={onClose}
      onBack={onBack}
      footer={
        (binary.updateAvailable || updating) && (
          <Button label="Update" loading={updating} loadingLabel="Updating" onClick={onUpdate} />
        )
      }
    >
      <div className="pb-2 text-[14px] leading-[1.25] text-ink-2">
        {`${chainLayerText(binary.chainLayer)} · 127.0.0.1:${binary.port}`}
      </div>
      <ValueRow label="Version" value={versionText} />
      <ValueRow label="Latest Release At" value={timeText(binary.remoteTimestampUnix)} />
      <ValueRow label="Installed At" value={timeText(binary.downloadedTimestampUnix)} />
      {binary.repoUrl && <CopyRow title="Repository" value={binary.repoUrl} />}
      <GroupTitle>Paths</GroupTitle>
      <CopyRow title="Binary Asset Path" value={binaryPath} />
      <GroupTitle>Hash Verification</GroupTitle>
      {binary.sha256 === '' ? (
        <div className="line-clamp-3 text-[14px] leading-[1.25] text-ink-2">No hash data available (re-download to verify)</div>
      ) : (
        <>
          <CopyRow title="Local SHA256" value={binary.sha256} />
          <div className="line-clamp-3 text-[14px] leading-[1.25] text-ink-2">
            Not compared — one of the two hashes is missing.
          </div>
        </>
      )}
    </Panel>
  );
}
