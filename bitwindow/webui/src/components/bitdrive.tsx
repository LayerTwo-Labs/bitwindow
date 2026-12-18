'use client';

import { useMutation, useQuery } from '@tanstack/react-query';
import { type ReactNode, useRef, useState } from 'react';
import { type Column, DataTable } from '@/components/data-table';
import { Dialog } from '@/components/dialog';
import {
  ArrowDownIcon,
  ArrowUpIcon,
  CaretDownIcon,
  CaretRightIcon,
  CheckIcon,
  CloseIcon,
  DownloadIcon,
  FolderIcon,
  UploadIcon,
} from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { TextArea } from '@/components/news-parts';
import { Button, Card, DotsMenu, FieldLabel, IconButton, InlineError, TextInput, cx } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { type BitDriveFile, BitDriveService, type PendingFile } from '@/gen/bitdrive/v1/bitdrive_pb';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import {
  canStore,
  fileDate,
  fileSizeText,
  filesSubtitle,
  newestFirst,
  type PickedFile,
  readPickedFile,
  stepFeeRate,
  storeContent,
  textError,
} from '@/lib/bitdrive';
import { downloadFile } from '@/lib/csv';
import { formatDay } from '@/lib/format';
import { usePhone } from '@/lib/phone';
import { useNetwork } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';
import { useStream } from '@/lib/stream';

const bitdriveKeys = {
  files: ['bitdrive', 'files'],
  pending: ['bitdrive', 'pending'],
};

type Tab = 'store' | 'files';

function useFiles() {
  const bitdrive = useBitwindowdClient(BitDriveService);
  return useQuery({
    queryKey: bitdriveKeys.files,
    queryFn: async () => newestFirst((await bitdrive.listFiles({})).files),
  });
}

/** The OP_RETURN files with no local copy. It reads again when bitwindowd indexes a new block. */
function usePending() {
  const bitdrive = useBitwindowdClient(BitDriveService);
  const query = useQuery({
    queryKey: bitdriveKeys.pending,
    queryFn: async () => (await bitdrive.scanForFiles({})).pendingFiles,
  });
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const tip = useRef<string | null>(null);
  useStream(
    (signal) => bitwindowd.watchSyncInfo({}, { signal }),
    (frame) => {
      const hash = frame.info?.tipBlockHash;
      if (hash === undefined || hash === tip.current) {
        return;
      }
      const first = tip.current === null;
      tip.current = hash;
      if (!first) {
        void query.refetch();
      }
    },
  );
  return query;
}

/** BitDrive: store text or a file in an OP_RETURN, and get the stored files back. */
export function BitDrivePage() {
  const phone = usePhone();
  const coin = useNetwork().ticker.name;
  const [tab, setTab] = useState<Tab>('store');
  const title = `Store Data on ${coin} Forever`;
  const subtitle = `BitDrive lets you permanently store files and text on the ${coin} blockchain. Your data becomes part of ${coin} history.`;

  const tabs = <Tabs tab={tab} onTab={setTab} />;
  const store = phone ? (
        <div className={cx('flex flex-col gap-5', tab !== 'store' && 'hidden')}>
          <StoreIntro coin={coin} />
          <StoreForm coin={coin} />
        </div>
      ) : (
        <div className={cx('flex shrink-0 flex-col gap-3 md:flex-row md:items-start', tab !== 'store' && 'hidden')}>
          <Card className="flex min-w-0 flex-1 flex-col gap-4 p-4">
            <h2 className="text-[16px] font-semibold">What do you want to store?</h2>
            <StoreForm coin={coin} fullWidthStore />
          </Card>
          <Card className="flex w-full shrink-0 flex-col gap-4 p-4 md:w-[380px]">
            <h2 className="text-[16px] font-semibold">How It Works</h2>
            <StoreIntro coin={coin} showTitle={false} />
          </Card>
        </div>
      );
  const body = (
    <>
      {store}
      {tab === 'files' && <MyFiles coin={coin} />}
    </>
  );

  if (phone) {
    return (
      <Card className={cx('flex flex-col', tab === 'files' ? 'min-h-0 flex-1' : 'shrink-0')}>
        <div className="flex flex-col gap-1 px-4 pt-[14px] pb-3">
          <h1 className="text-[16px] font-semibold">{title}</h1>
          <p className="text-[13px] text-ink-2">{subtitle}</p>
        </div>
        <div className="px-4 pb-3">{tabs}</div>
        <div className="flex min-h-0 flex-1 flex-col px-4 pb-4">{body}</div>
      </Card>
    );
  }
  return (
    <>
      <Card className="flex shrink-0 flex-col gap-1 px-4 py-[14px]">
        <h1 className="text-[15px] font-semibold">{title}</h1>
        <p className="text-[13px] text-ink-2">{subtitle}</p>
      </Card>
      {tabs}
      {body}
    </>
  );
}

function Tabs({ tab, onTab }: { tab: Tab; onTab: (tab: Tab) => void }) {
  const items: { id: Tab; label: string }[] = [
    { id: 'store', label: 'Store' },
    { id: 'files', label: 'My Files' },
  ];
  return (
    <div role="tablist" aria-label="BitDrive" className="flex shrink-0 self-start rounded-card bg-sunken p-[3px]">
      {items.map((item) => (
        <button
          key={item.id}
          type="button"
          role="tab"
          aria-selected={item.id === tab}
          onClick={() => onTab(item.id)}
          className={cx(
            'flex h-[30px] items-center rounded-control px-4 text-[14px] whitespace-nowrap',
            item.id === tab ? 'bg-surface font-semibold text-ink' : 'text-ink-2 hover:text-ink',
          )}
        >
          {item.label}
        </button>
      ))}
    </div>
  );
}

function StoreIntro({ coin, showTitle = true }: { coin: string; showTitle?: boolean }) {
  const list = (items: string[]) => (
    <ul className="flex flex-col gap-1 text-[13px] text-ink-2">
      {items.map((item) => (
        <li key={item}>{item}</li>
      ))}
    </ul>
  );
  return (
    <div className="flex flex-col gap-2">
      {showTitle && <h2 className="text-[15px] font-semibold">How It Works</h2>}
      {list([
        '1. Enter text or choose a file (max 1 MB)',
        '2. Optionally encrypt with your wallet key',
        `3. Click "Store on ${coin}" to save forever`,
        `4. Data is embedded in ${coin} transactions`,
      ])}
      <h2 className="mt-3 text-[15px] font-semibold">Why Use BitDrive?</h2>
      {list([
        `• Permanent storage - data lives as long as ${coin}`,
        '• Censorship resistant - no one can delete it',
        '• Encryption option for private data',
        '• Prove you knew something at a specific time',
      ])}
    </div>
  );
}

function FilePickButton({ onFile, children }: { onFile: (file: File) => void; children: ReactNode }) {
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
      <Button variant="secondary" className="shrink-0 gap-2" onClick={() => input.current?.click()}>
        {children}
      </Button>
    </>
  );
}

function StoreForm({ coin, fullWidthStore = false }: { coin: string; fullWidthStore?: boolean }) {
  const bitdrive = useBitwindowdClient(BitDriveService);
  const walletPassword = useWalletPassword('bitdrive-password');
  const [text, setText] = useState('');
  const [file, setFile] = useState<PickedFile | null>(null);
  const [fileError, setFileError] = useState<string | null>(null);
  const [storeError, setStoreError] = useState<string | null>(null);
  const [stored, setStored] = useState<string | null>(null);
  const [advanced, setAdvanced] = useState(false);
  const [encrypt, setEncrypt] = useState(true);
  const [feeRate, setFeeRate] = useState('1');
  const [busy, setBusy] = useState(false);

  const tooLong = textError(text);
  const ready = canStore(text, file, feeRate);

  const changeText = (value: string) => {
    setText(value);
    setFileError(null);
    setStoreError(null);
    setStored(null);
    if (value !== '') {
      setFile(null);
    }
  };

  const pick = async (picked: File) => {
    setFileError(null);
    setStoreError(null);
    setStored(null);
    try {
      const read = await readPickedFile(picked);
      if ('error' in read) {
        setFileError(read.error);
        return;
      }
      setFile(read);
      setText('');
    } catch (err) {
      setFileError(`Error reading file: ${errorText(err)}`);
    }
  };

  const store = async () => {
    if (busy || !ready) {
      return;
    }
    const options = walletPassword.take();
    setBusy(true);
    setStoreError(null);
    setStored(null);
    try {
      const res = await bitdrive.storeFile(
        { ...storeContent(text, file), encrypt, feeSatPerVbyte: BigInt(feeRate.trim()) },
        options,
      );
      setText('');
      setFile(null);
      setStored(res.txid);
    } catch (err) {
      setStoreError(`Failed to store content: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  const storeButton = (
    <Button type="submit" busy={busy} disabled={!ready} className={cx(fullWidthStore && 'w-full')}>
      Store on {coin}
    </Button>
  );
  const toggle = (
    <button
      type="button"
      aria-expanded={advanced}
      onClick={() => setAdvanced(!advanced)}
      className="flex min-h-9 items-center gap-1 text-[12px] text-ink-2 hover:text-ink"
    >
      {advanced ? <CaretDownIcon size={16} /> : <CaretRightIcon size={16} />}
      Advanced settings
    </button>
  );
  const errors = (
    <>
      <InlineError>{storeError}</InlineError>
      {stored && (
        <div role="status" className="text-[13px] break-all">
          Content stored on {coin}! Transaction ID: {stored}
        </div>
      )}
    </>
  );

  return (
    <form
      className="flex flex-col gap-4"
      onSubmit={(e) => {
        e.preventDefault();
        void store();
      }}
    >
      {!fullWidthStore && <h2 className="text-[15px] font-semibold">What do you want to store?</h2>}
      <TextArea id="bitdrive-text" label="Text to store" value={text} onChange={changeText} placeholder="Write anything here..." rows={4} />
      <InlineError>{tooLong}</InlineError>
      <div className="flex items-center gap-4">
        <div className="h-px flex-1 bg-line" />
        <span className="text-[12px] text-ink-2">OR</span>
        <div className="h-px flex-1 bg-line" />
      </div>
      <div className="flex min-w-0 items-center gap-2">
        <FilePickButton onFile={(f) => void pick(f)}>
          <UploadIcon size={14} />
          Choose File
        </FilePickButton>
        {file ? (
          <>
            <span className="min-w-0 flex-1 truncate text-[13px]" title={file.name}>
              {file.name}
            </span>
            <IconButton label="Clear file" className="h-9 w-9 shrink-0 bg-transparent" onClick={() => setFile(null)}>
              <CloseIcon size={14} />
            </IconButton>
          </>
        ) : (
          <span className="min-w-0 flex-1 truncate text-[12px] text-ink-2">No file selected</span>
        )}
      </div>
      <InlineError>{fileError}</InlineError>
      {!fullWidthStore && walletPassword.field}
      {fullWidthStore ? (
        toggle
      ) : (
        <div className="flex items-center justify-between gap-2">
          {toggle}
          {storeButton}
        </div>
      )}
      {!fullWidthStore && errors}
      {advanced && (
        <div className="flex flex-col gap-3 rounded-control bg-canvas p-3">
          <button
            type="button"
            role="checkbox"
            aria-checked={encrypt}
            onClick={() => setEncrypt(!encrypt)}
            className="flex min-h-9 items-center gap-2 self-start text-left text-[13px]"
          >
            <span
              className={cx(
                'flex h-[18px] w-[18px] shrink-0 items-center justify-center rounded-small border',
                encrypt ? 'border-accent bg-accent text-surface' : 'border-disabled bg-surface',
              )}
            >
              {encrypt && <CheckIcon size={12} />}
            </span>
            Encrypt content (uses your wallet key)
          </button>
          <div className="flex items-end gap-2">
            <div className="w-[150px]">
              <FieldLabel htmlFor="bitdrive-fee">Fee rate (sat/vB)</FieldLabel>
              <TextInput
                id="bitdrive-fee"
                inputMode="numeric"
                placeholder="1"
                value={feeRate}
                onChange={(e) => {
                  setFeeRate(e.target.value);
                  setStoreError(null);
                }}
              />
            </div>
            <IconButton label="Raise fee rate" className="h-10 w-10" onClick={() => setFeeRate(stepFeeRate(feeRate, 1))}>
              <ArrowUpIcon size={14} />
            </IconButton>
            <IconButton label="Lower fee rate" className="h-10 w-10" onClick={() => setFeeRate(stepFeeRate(feeRate, -1))}>
              <ArrowDownIcon size={14} />
            </IconButton>
          </div>
        </div>
      )}
      {fullWidthStore && (
        <>
          {walletPassword.field}
          {storeButton}
          {errors}
        </>
      )}
    </form>
  );
}

function MyFiles({ coin }: { coin: string }) {
  const phone = usePhone();
  const files = useFiles();
  const pending = usePending();
  const [saving, setSaving] = useState<BitDriveFile | null>(null);
  const [downloading, setDownloading] = useState(false);
  const scan = useMutation({ mutationFn: () => pending.refetch({ throwOnError: true }) });

  const list = files.data ?? [];
  const pendingFiles: PendingFile[] = pending.data ?? [];
  const title = `Your files stored on ${coin}`;
  const subtitle = filesSubtitle(list.length, pendingFiles.length);
  const error = files.error ?? pending.error;

  const scanButton = (
    <Button
      variant={phone && pendingFiles.length === 0 ? 'primary' : 'secondary'}
      busy={scan.isPending}
      className="h-8 px-3"
      onClick={() => scan.mutate()}
    >
      Scan for new
    </Button>
  );

  const empty = (
    <div className="flex flex-1 flex-col items-center justify-center gap-4 px-4 py-8 text-center">
      {!phone && <FolderIcon size={48} className="text-ink-2" />}
      <span className="text-[13px] text-ink-2">No files downloaded yet</span>
      {!phone && <span className="text-[12px] text-ink-2">Click "Scan for new" to find files stored on {coin}</span>}
    </div>
  );

  const content =
    files.data === undefined ? (
      !files.error && <div className="px-4 py-2 text-[13px] text-ink-2">Loading files</div>
    ) : list.length === 0 ? (
      empty
    ) : phone ? (
      <PhoneList files={list} onSave={setSaving} />
    ) : (
      <FilesTable files={list} onSave={setSaving} />
    );

  return (
    <>
      {phone ? (
        <div className="flex min-h-0 flex-1 flex-col gap-1">
          <h2 className="text-[15px] font-semibold">{title}</h2>
          <p className="text-[12px] text-ink-2">{subtitle}</p>
          <div className="mt-1 mb-3 flex flex-wrap gap-2">
            {scanButton}
            <Button
              variant={pendingFiles.length > 0 ? 'primary' : 'secondary'}
              disabled={pendingFiles.length === 0}
              className="h-8 px-3"
              onClick={() => setDownloading(true)}
            >
              Download all
            </Button>
          </div>
          {error && <InlineError>{errorText(error)}</InlineError>}
          {content}
        </div>
      ) : (
        <Card className="flex min-h-0 min-w-0 flex-1 flex-col">
          <div className="flex flex-wrap items-center gap-2 px-4 pt-[14px] pb-[10px]">
            <div className="flex min-w-[140px] flex-1 flex-col gap-0.5">
              <h2 className="text-[16px] font-semibold">{title}</h2>
              <p className="text-[13px] text-ink-2">{subtitle}</p>
            </div>
            {scanButton}
            <DotsMenu
              label="More actions"
              items={[
                {
                  label: 'Download all',
                  onSelect: () => {
                    if (pendingFiles.length > 0) {
                      setDownloading(true);
                    }
                  },
                },
              ]}
            />
          </div>
          {error && (
            <div className="px-4 pb-2">
              <InlineError>{errorText(error)}</InlineError>
            </div>
          )}
          {content}
        </Card>
      )}
      {saving && <SaveFileDialog file={saving} onClose={() => setSaving(null)} />}
      {downloading && (
        <DownloadAllDialog
          count={pendingFiles.length}
          onDone={async () => {
            await Promise.all([files.refetch(), pending.refetch()]);
          }}
          onClose={() => setDownloading(false)}
        />
      )}
    </>
  );
}

function FilesTable({ files, onSave }: { files: BitDriveFile[]; onSave: (file: BitDriveFile) => void }) {
  const columns: Column<BitDriveFile>[] = [
    { key: 'date', label: 'Date', width: '120px', cell: (f) => formatDay(fileDate(f)) },
    {
      key: 'name',
      label: 'Name',
      width: 'minmax(140px,1fr)',
      cell: (f) => <span title={f.filename}>{f.filename}</span>,
    },
    { key: 'size', label: 'Size', width: '90px', right: true, cell: (f) => fileSizeText(Number(f.sizeBytes)) },
  ];
  return (
    <DataTable
      label="BitDrive files"
      columns={columns}
      rows={files}
      rowId={(f) => f.txid}
      empty="No files downloaded yet"
      onSelect={onSave}
      menu={(f) => [{ label: 'Save File', onSelect: () => onSave(f) }]}
      fit
      className="mx-2 pb-2"
    />
  );
}

function PhoneList({ files, onSave }: { files: BitDriveFile[]; onSave: (file: BitDriveFile) => void }) {
  return (
    <ul aria-label="BitDrive files" className="flex min-h-0 flex-col overflow-y-auto border-t border-sunken">
      {files.map((f) => (
        <li key={f.txid} className="border-b border-sunken">
          <button
            type="button"
            className="flex min-h-[55px] w-full min-w-0 items-center gap-3 py-[10px] text-left"
            onClick={() => onSave(f)}
          >
            <span className="flex min-w-0 flex-1 flex-col gap-0.5">
              <span className="truncate text-[13px] font-semibold">{f.filename}</span>
              <span className="text-[12px] text-ink-2">{formatDay(fileDate(f))}</span>
            </span>
            <span className="shrink-0 text-[13px]">{fileSizeText(Number(f.sizeBytes))}</span>
            <DownloadIcon size={14} className="shrink-0 text-ink-2" />
          </button>
        </li>
      ))}
    </ul>
  );
}

function SaveFileDialog({ file, onClose }: { file: BitDriveFile; onClose: () => void }) {
  const bitdrive = useBitwindowdClient(BitDriveService);
  const walletPassword = useWalletPassword('bitdrive-save-password', true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const save = async () => {
    if (busy) {
      return;
    }
    const options = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      const res = await bitdrive.getFile({ id: file.id }, options);
      downloadFile(file.filename, new Uint8Array(res.content), 'application/octet-stream');
      onClose();
    } catch (err) {
      setError(errorText(err));
      setBusy(false);
    }
  };

  return (
    <Dialog title="Save File" onClose={onClose} onSubmit={() => void save()} closable={!busy} className="w-[480px]">
      <div className="flex flex-col gap-0.5 text-[13px]">
        <span className="font-semibold break-all">{file.filename}</span>
        <span className="text-ink-2">
          {fileSizeText(Number(file.sizeBytes))}
          {file.encrypted ? ' · Encrypted on chain' : ''}
        </span>
      </div>
      {walletPassword.field}
      <InlineError>{error}</InlineError>
      <Button type="submit" busy={busy} className="w-full">
        Save File
      </Button>
    </Dialog>
  );
}

function DownloadAllDialog({
  count,
  onDone,
  onClose,
}: {
  count: number;
  onDone: () => Promise<void>;
  onClose: () => void;
}) {
  const bitdrive = useBitwindowdClient(BitDriveService);
  const walletPassword = useWalletPassword('bitdrive-download-password', true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const download = async () => {
    if (busy) {
      return;
    }
    const options = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      const res = await bitdrive.downloadPendingFiles({}, options);
      await onDone();
      if (res.failedCount > 0) {
        setError(`${res.downloadedCount} files downloaded, ${res.failedCount} failed`);
        setBusy(false);
        return;
      }
      onClose();
    } catch (err) {
      setError(errorText(err));
      setBusy(false);
    }
  };

  return (
    <Dialog
      title="Download all"
      subtitle={`${count} pending ${count === 1 ? 'file' : 'files'}`}
      onClose={onClose}
      onSubmit={() => void download()}
      closable={!busy}
      className="w-[480px]"
    >
      {walletPassword.field}
      <InlineError>{error}</InlineError>
      <Button type="submit" busy={busy} className="w-full">
        Download all
      </Button>
    </Dialog>
  );
}
