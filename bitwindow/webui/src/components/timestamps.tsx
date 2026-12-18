'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { usePathname, useRouter, useSearchParams } from 'next/navigation';
import { type ReactNode, useEffect, useRef, useState } from 'react';
import { type Column, DataTable } from '@/components/data-table';
import { Dialog } from '@/components/dialog';
import { CopyIcon, FileTextIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { SendReceiveTabs } from '@/components/send';
import {
  Button,
  Card,
  DetailGroup,
  IconButton,
  InlineError,
  SidePanel,
  StatusChip,
  StatusDot,
  copyText,
} from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { type FileTimestamp, MiscService } from '@/gen/misc/v1/misc_pb';
import { usePhone } from '@/lib/phone';
import { useSync } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';
import {
  awaitsBlock,
  confirmedAtText,
  fileSizeText,
  readPickedFile,
  shortHash,
  showsConfirmations,
  statusLabel,
  statusTone,
} from '@/lib/timestamps';

const timestampsKey = ['timestamps'];
const pollMs = 10_000;
const intro =
  'Upload a file (max 1MB) to timestamp on the Bitcoin blockchain. This will create a permanent, verifiable proof that the file existed at this time.';
const verifyIntro = 'Select a file to check if it has been timestamped on the Bitcoin blockchain.';

function useTimestamps() {
  const misc = useBitwindowdClient(MiscService);
  return useQuery({
    queryKey: timestampsKey,
    queryFn: async () => (await misc.listTimestamps({})).timestamps,
    refetchInterval: (query) => (query.state.data?.some(awaitsBlock) ? pollMs : false),
  });
}

/** The Timestamps tab: the list of file timestamps, a new timestamp and a file check. */
export function TimestampsPage() {
  const timestamps = useTimestamps();
  const queryClient = useQueryClient();
  const router = useRouter();
  const path = usePathname();
  const params = useSearchParams();
  const phone = usePhone();
  const [selectedId, setSelectedId] = useState<bigint | null>(null);
  const [dialog, setDialog] = useState<'create' | 'verify' | null>(null);

  const blocks = useSync().data?.mainchain?.blocks;
  const refetch = timestamps.refetch;
  const seenBlocks = useRef(blocks);
  useEffect(() => {
    if (blocks === undefined || blocks === seenBlocks.current) {
      return;
    }
    const first = seenBlocks.current === undefined;
    seenBlocks.current = blocks;
    if (!first) {
      void refetch();
    }
  }, [blocks, refetch]);

  const createAsked = params.get('create') === '1';
  const leaveCreate = useRef(() => router.replace(path));
  leaveCreate.current = () => router.replace(path);
  useEffect(() => {
    if (createAsked) {
      setDialog('create');
      leaveCreate.current();
    }
  }, [createAsked]);

  const list = timestamps.data ?? [];
  const selected = selectedId === null ? null : (list.find((t) => t.id === selectedId) ?? null);
  const empty = timestamps.data !== undefined && list.length === 0;

  const onCreated = async (id: bigint) => {
    const res = await refetch();
    if (res.error) {
      throw res.error;
    }
    if (!res.data?.some((t) => t.id === id)) {
      throw new Error(`timestamp ${id} is not in the list`);
    }
    setSelectedId(id);
    setDialog(null);
  };

  const rowMenu = (t: FileTimestamp) => [
    { label: 'View Details', onSelect: () => setSelectedId(t.id) },
    { label: 'Copy hash', onSelect: () => void copyText(t.fileHash) },
  ];

  return (
    <>
      <SendReceiveTabs />
      <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
        {!(phone && selected) && (
          <Card className="flex min-h-0 min-w-0 flex-1 flex-col">
            <div className="flex flex-wrap items-center gap-2 px-4 pt-[14px] pb-[10px]">
              <h2 className="min-w-[140px] flex-1 text-[16px] font-semibold">File Timestamps</h2>
              {list.length > 0 && (
                <div className="flex flex-wrap gap-2">
                  <Button variant="secondary" className="h-8 px-3" onClick={() => setDialog('verify')}>
                    Verify File
                  </Button>
                  <Button className="h-8 px-3" onClick={() => setDialog('create')}>
                    Timestamp New File
                  </Button>
                </div>
              )}
            </div>
            {timestamps.error && (
              <div className="px-4 pb-2">
                <InlineError>{errorText(timestamps.error)}</InlineError>
              </div>
            )}
            {empty ? (
              <div className="flex flex-1 flex-col items-center justify-center gap-4 px-4 py-8">
                <h3 className="text-[15px] font-semibold">No timestamps yet</h3>
                <div className="flex flex-wrap justify-center gap-2">
                  <Button variant="secondary" onClick={() => setDialog('verify')}>
                    Verify a File
                  </Button>
                  <Button onClick={() => setDialog('create')}>Timestamp Your First File</Button>
                </div>
              </div>
            ) : timestamps.data === undefined ? (
              !timestamps.error && <div className="px-4 pt-2 pb-4 text-[13px] text-ink-2">Loading timestamps</div>
            ) : phone ? (
              <PhoneList timestamps={list} onView={(t) => setSelectedId(t.id)} />
            ) : (
              <TimestampsTable
                timestamps={list}
                selected={selected?.id ?? null}
                onSelect={(t) => setSelectedId(t.id === selectedId ? null : t.id)}
                menu={rowMenu}
              />
            )}
          </Card>
        )}
        {selected && <TimestampPanel timestamp={selected} onClose={() => setSelectedId(null)} />}
      </div>
      {dialog === 'create' && <CreateTimestampDialog onCreated={onCreated} onClose={() => setDialog(null)} />}
      {dialog === 'verify' && (
        <VerifyTimestampDialog
          onVerified={() => void queryClient.invalidateQueries({ queryKey: timestampsKey })}
          onClose={() => setDialog(null)}
        />
      )}
    </>
  );
}

function StatusLabel({ timestamp }: { timestamp: FileTimestamp }) {
  return (
    <span className="flex min-w-0 items-center gap-1.5">
      <StatusDot tone={statusTone(timestamp.status)} />
      <span className="truncate">{statusLabel(timestamp)}</span>
    </span>
  );
}

function TimestampsTable({
  timestamps,
  selected,
  onSelect,
  menu,
}: {
  timestamps: FileTimestamp[];
  selected: bigint | null;
  onSelect: (t: FileTimestamp) => void;
  menu: (t: FileTimestamp) => { label: string; onSelect: () => void }[];
}) {
  const columns: Column<FileTimestamp>[] = [
    {
      key: 'filename',
      label: 'Filename',
      width: 'minmax(140px,1fr)',
      cell: (t) => <span title={t.filename}>{t.filename}</span>,
    },
    {
      key: 'hash',
      label: 'Hash',
      width: '200px',
      cell: (t) => <span title={t.fileHash}>{shortHash(t.fileHash)}</span>,
    },
    { key: 'timestamped', label: 'Timestamped', width: '120px', cell: (t) => confirmedAtText(t.confirmedAt) },
    { key: 'status', label: 'Status', width: '150px', cell: (t) => <StatusLabel timestamp={t} /> },
    {
      key: 'height',
      label: 'Block Height',
      width: '100px',
      right: true,
      cell: (t) => (t.blockHeight === undefined ? '-' : t.blockHeight.toString()),
    },
  ];
  return (
    <DataTable
      label="File Timestamps"
      columns={columns}
      rows={timestamps}
      rowId={(t) => `${t.id}`}
      empty="No timestamps yet"
      selected={selected === null ? null : `${selected}`}
      onSelect={onSelect}
      menu={menu}
      fit
      className="mx-2 pb-2"
    />
  );
}

function PhoneList({ timestamps, onView }: { timestamps: FileTimestamp[]; onView: (t: FileTimestamp) => void }) {
  return (
    <ul aria-label="File Timestamps" className="flex min-h-0 flex-1 flex-col overflow-auto px-4 pb-2">
      {timestamps.map((t) => (
        <li key={`${t.id}`} className="shrink-0 border-b border-sunken">
          <button
            type="button"
            className="flex min-h-[55px] w-full min-w-0 flex-col justify-center gap-0.5 py-[10px] text-left"
            onClick={() => onView(t)}
          >
            <span className="w-full truncate text-[13px] font-semibold">{t.filename}</span>
            <span className="flex w-full min-w-0 items-center gap-3 text-[12px] text-ink-2">
              <StatusLabel timestamp={t} />
              <span className="ml-auto shrink-0">{confirmedAtText(t.confirmedAt)}</span>
            </span>
          </button>
        </li>
      ))}
    </ul>
  );
}

function Stacked({ label, value, copy }: { label: string; value: string; copy?: string }) {
  return (
    <div className="flex items-start gap-2 text-[13px] leading-4">
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <div className="text-ink-2">{label}</div>
        <div className="font-semibold break-all">{value}</div>
      </div>
      {copy && (
        <IconButton label={copy} className="shrink-0" onClick={() => void copyText(value)}>
          <CopyIcon size={12} />
        </IconButton>
      )}
    </div>
  );
}

function TimestampPanel({ timestamp: t, onClose }: { timestamp: FileTimestamp; onClose: () => void }) {
  return (
    <SidePanel title="Timestamp Details" onClose={onClose}>
      <div className="flex flex-col gap-0.5">
        <div className="text-[12px] text-ink-2">Filename</div>
        <div className="text-[24px] leading-[30px] font-semibold break-all">{t.filename}</div>
      </div>
      <div className="flex items-center gap-2">
        <div className="text-[12px] text-ink-2">Status</div>
        <StatusChip tone={statusTone(t.status)} label={t.status.toUpperCase()} />
      </div>
      <DetailGroup title="Details">
        <Stacked label="File Hash" value={t.fileHash} copy="Copy hash" />
        <Stacked label="Timestamped" value={confirmedAtText(t.confirmedAt)} />
        {showsConfirmations(t) && <Stacked label="Confirmations" value={`${t.confirmations}`} />}
        {t.txid !== undefined && <Stacked label="Transaction ID" value={t.txid} copy="Copy transaction ID" />}
        {t.blockHeight !== undefined && <Stacked label="Block Height" value={t.blockHeight.toString()} />}
      </DetailGroup>
    </SidePanel>
  );
}

/** A button that opens the browser file picker. */
function FilePickButton({
  label,
  variant,
  busy,
  disabled,
  className,
  onFile,
}: {
  label: string;
  variant: 'primary' | 'secondary' | 'ghost';
  busy?: boolean;
  disabled?: boolean;
  className?: string;
  onFile: (file: File) => void;
}) {
  const input = useRef<HTMLInputElement>(null);
  return (
    <>
      <input
        ref={input}
        type="file"
        className="hidden"
        tabIndex={-1}
        aria-hidden="true"
        onChange={(e) => {
          const file = e.target.files?.[0];
          e.target.value = '';
          if (file) {
            onFile(file);
          }
        }}
      />
      <Button
        variant={variant}
        busy={busy}
        disabled={disabled}
        className={className}
        onClick={() => input.current?.click()}
      >
        {label}
      </Button>
    </>
  );
}

type PickedFile = { name: string; size: number; bytes: Uint8Array };

function CreateTimestampDialog({
  onCreated,
  onClose,
}: {
  onCreated: (id: bigint) => Promise<void>;
  onClose: () => void;
}) {
  const misc = useBitwindowdClient(MiscService);
  const walletPassword = useWalletPassword('timestamp-password');
  const [file, setFile] = useState<PickedFile | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const pick = async (picked: File) => {
    try {
      const read = await readPickedFile(picked);
      if ('error' in read) {
        setError(read.error);
        return;
      }
      setFile({ name: picked.name, size: picked.size, bytes: read.bytes });
      setError(null);
    } catch (err) {
      setError(`Failed to pick file: ${errorText(err)}`);
    }
  };

  const submit = async () => {
    if (busy) {
      return;
    }
    if (!file) {
      setError('Please select a file first');
      return;
    }
    const passwordOptions = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      const created = await misc.timestampFile({ filename: file.name, fileData: file.bytes }, passwordOptions);
      await onCreated(created.id);
    } catch (err) {
      setError(errorText(err));
      setBusy(false);
    }
  };

  return (
    <Dialog
      title="Timestamp a File"
      onClose={onClose}
      onSubmit={() => void submit()}
      closable={!busy}
      className="w-[480px]"
    >
      <p className="text-[13px] text-ink-2">{intro}</p>
      <div className="flex items-center gap-2 rounded-control bg-sunken py-1.5 pr-1.5 pl-3">
        <FileTextIcon size={14} className="shrink-0 text-ink-2" />
        {file ? (
          <div className="flex min-w-0 flex-1 flex-col">
            <span className="truncate text-[13px]">{file.name}</span>
            <span className="text-[12px] text-ink-2">Size: {fileSizeText(file.size)}</span>
          </div>
        ) : (
          <span className="min-w-0 flex-1 truncate text-[13px] text-ink-2">No file selected</span>
        )}
        <FilePickButton
          label={file ? 'Change File' : 'Choose File'}
          variant="ghost"
          disabled={busy}
          className="h-8 shrink-0 px-3"
          onFile={(f) => void pick(f)}
        />
      </div>
      {walletPassword.field}
      <InlineError>{error}</InlineError>
      <Button type="submit" busy={busy} disabled={!file} className="w-full">
        Timestamp File
      </Button>
    </Dialog>
  );
}

function ResultGroup({ children }: { children: ReactNode }) {
  return <div className="flex flex-col gap-[13px] rounded-control bg-chip px-3 py-[13px] text-[13px]">{children}</div>;
}

function VerifyTimestampDialog({ onVerified, onClose }: { onVerified: () => void; onClose: () => void }) {
  const misc = useBitwindowdClient(MiscService);
  const [filename, setFilename] = useState<string | null>(null);
  const [found, setFound] = useState<FileTimestamp | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const pick = async (picked: File) => {
    setFilename(picked.name);
    setFound(null);
    setError(null);
    setBusy(true);
    try {
      const read = await readPickedFile(picked);
      if ('error' in read) {
        setError(read.error);
        return;
      }
      const res = await misc.verifyTimestamp({ fileData: read.bytes, filename: picked.name });
      if (!res.timestamp) {
        throw new Error('the daemon sent no timestamp');
      }
      setFound(res.timestamp);
      onVerified();
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Dialog title="Verify a Timestamp" onClose={onClose} onSubmit={onClose} className="w-[480px]">
      <p className="text-[13px] text-ink-2">{verifyIntro}</p>
      {found && (
        <ResultGroup>
          <div className="flex items-start gap-1.5">
            <StatusDot tone="success" className="mt-[5px]" />
            <span className="min-w-0 break-words">
              {found.filename} was timestamped at {confirmedAtText(found.confirmedAt)}
            </span>
          </div>
          {found.blockHeight !== undefined && <Stacked label="Block:" value={found.blockHeight.toString()} />}
          {found.txid !== undefined && <Stacked label="Transaction:" value={found.txid} />}
        </ResultGroup>
      )}
      {error && (
        <ResultGroup>
          {filename && <span className="break-all">{filename}</span>}
          <div role="alert" className="flex items-start gap-1.5 text-negative">
            <StatusDot tone="error" className="mt-[5px]" />
            <span className="min-w-0 break-words">{error}</span>
          </div>
        </ResultGroup>
      )}
      <FilePickButton
        label="Choose File"
        variant="primary"
        busy={busy}
        className="w-full"
        onFile={(f) => void pick(f)}
      />
    </Dialog>
  );
}
