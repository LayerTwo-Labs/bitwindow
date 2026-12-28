'use client';

import { useMutation, useQuery } from '@tanstack/react-query';
import { useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { useCopy } from '@/components/modern/copy';
import { Field, FieldButton } from '@/components/modern/field';
import { useFilePicker } from '@/components/modern/file-pick';
import { ListCard, Panel, ToolPage } from '@/components/modern/page';
import {
  Action,
  ActionRow,
  Button,
  CardError,
  FactRow,
  FormError,
  GroupTitle,
  Link,
  Note,
  PillTabs,
  Row,
  SwitchRow,
  ValueRow,
} from '@/components/modern/parts';
import { TransactionDialog } from '@/components/transaction-dialog';
import { type BitDriveFile, BitDriveService, type PendingFile } from '@/gen/bitdrive/v1/bitdrive_pb';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import {
  canStore,
  fileDate,
  fileSizeText,
  newestFirst,
  type PickedFile,
  readPickedFile,
  stepFeeRate,
  storeContent,
  textError,
} from '@/lib/bitdrive';
import { downloadFile } from '@/lib/csv';
import { formatDay, formatTime, shortId } from '@/lib/format';
import { usePhone } from '@/lib/phone';
import { useNetwork } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';
import { useStream } from '@/lib/stream';
import type { Ticker } from '@/lib/ticker';

const bitdriveKeys = {
  files: ['bitdrive', 'files'],
  pending: ['bitdrive', 'pending'],
  dir: ['bitdrive', 'dir'],
};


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

/** "Encrypted", "Text", or the file type in capitals. */
function kindOf(fileType: string, encrypted: boolean): string {
  return encrypted ? 'Encrypted' : fileType === 'txt' ? 'Text' : fileType.toUpperCase();
}

const joined = (parts: string[]) => parts.filter((p) => p !== '').join(' · ');

type Shown = { kind: 'store' } | { kind: 'file'; txid: string };

/** BitDrive: the files that this wallet stored on the chain. Store puts text or a file in an OP_RETURN. */
export function BitDrivePage() {
  const ticker = useNetwork().ticker;
  const files = useFiles();
  const pending = usePending();
  const bitdrive = useBitwindowdClient(BitDriveService);
  const [shown, setShown] = useState<Shown | null>(null);
  const [txid, setTxid] = useState<string | null>(null);
  const scan = useMutation({ mutationFn: () => pending.refetch({ throwOnError: true }) });
  const download = useMutation({
    mutationFn: async () => {
      const res = await bitdrive.downloadPendingFiles({});
      await Promise.all([files.refetch(), pending.refetch()]);
      if (res.failedCount > 0) {
        throw new Error(`${res.downloadedCount} files downloaded, ${res.failedCount} failed`);
      }
    },
  });

  const dir = useQuery({
    queryKey: bitdriveKeys.dir,
    queryFn: async () => (await bitdrive.getBitdriveDir({})).path,
  });
  const openDir = useMutation({ mutationFn: async () => void (await bitdrive.openBitdriveDir({})) });
  const phone = usePhone();
  const folder = dir.data !== undefined && !phone;

  const list = files.data ?? [];
  const pendingFiles: PendingFile[] = pending.data ?? [];
  const failed = files.error ?? pending.error ?? scan.error ?? download.error ?? openDir.error;
  const open = shown?.kind === 'file' ? (list.find((f) => f.txid === shown.txid) ?? null) : null;
  const close = () => setShown(null);
  const canDownload = pendingFiles.length > 0 && !download.isPending;

  const panel =
    shown?.kind === 'store' ? (
      <StorePanel ticker={ticker} onStored={() => void files.refetch()} onClose={close} />
    ) : open ? (
      <FilePanel key={open.txid} file={open} onTransaction={setTxid} onClose={close} />
    ) : undefined;

  return (
    <ToolPage title="BitDrive" panel={panel}>
      <ActionRow>
        <Action icon="plus" label="Store" onClick={() => setShown({ kind: 'store' })} />
        <Action icon="refreshCw" label="Scan" loading={scan.isPending} onClick={scan.isPending ? null : () => scan.mutate()} />
        <Action
          icon="arrowDown"
          label="Download All"
          loading={download.isPending}
          onClick={canDownload ? () => download.mutate() : null}
        />
        {folder && <Action icon="folderOpen" label="Open Folder" onClick={() => openDir.mutate()} />}
      </ActionRow>
      <ListCard
        title="My Files"
        error={failed ? errorText(failed) : null}
        loading={files.isPending ? 'Loading files' : null}
        empty="No files downloaded yet"
      >
        {[
          ...pendingFiles.map((f) => (
            <FactRow
              key={f.txid}
              icon="fileText"
              title={f.filename}
              subtitle={joined([
                'Not downloaded',
                kindOf(f.fileType, f.encrypted),
                f.timestamp > 0 ? formatDay(new Date(f.timestamp * 1000)) : '',
              ])}
              trailing={<Link label="Download" onClick={download.isPending ? null : () => download.mutate()} />}
            />
          )),
          ...list.map((f) => (
            <Row
              key={f.txid}
              icon="fileText"
              title={f.filename}
              subtitle={joined([kindOf(f.fileType, f.encrypted), fileSizeText(Number(f.sizeBytes)), formatDay(fileDate(f))])}
              onClick={() => setShown(open?.txid === f.txid ? null : { kind: 'file', txid: f.txid })}
            />
          )),
        ]}
      </ListCard>
      {txid && <TransactionDialog txid={txid} onClose={() => setTxid(null)} />}
    </ToolPage>
  );
}

/** One stored file: its type, size, date and transaction. Save File downloads it. */
function FilePanel({ file, onTransaction, onClose }: { file: BitDriveFile; onTransaction: (txid: string) => void; onClose: () => void }) {
  const bitdrive = useBitwindowdClient(BitDriveService);
  const { copy, error: copyError } = useCopy();
  const save = useMutation({
    mutationFn: async () => {
      const res = await bitdrive.getFile({ id: file.id });
      downloadFile(file.filename, new Uint8Array(res.content), 'application/octet-stream');
    },
  });
  return (
    <Panel
      title={file.filename}
      onClose={onClose}
      footer={
        <>
          <FormError error={save.error ? errorText(save.error) : null} />
          <Button label="Save File" loading={save.isPending} onClick={() => save.mutate()} />
        </>
      }
    >
      <ValueRow label="Type" value={kindOf(file.fileType, false)} />
      <ValueRow label="Encrypted" value={file.encrypted ? 'Yes' : 'No'} />
      <ValueRow label="Size" value={fileSizeText(Number(file.sizeBytes))} />
      <ValueRow label="Date" value={formatTime(fileDate(file))} />
      <ValueRow label="Transaction" value={shortId(file.txid)} title={file.txid} onClick={() => copy(file.txid)} />
      <CardError error={copyError} />
      <GroupTitle>Other Actions</GroupTitle>
      <Row icon="arrowRightLeft" title="Show Transaction" onClick={() => onTransaction(file.txid)} />
    </Panel>
  );
}

const modes = [
  { id: 'text', label: 'Text' },
  { id: 'file', label: 'File' },
] as const;

/** Stores a text or a file on the chain. */
function StorePanel({ ticker, onStored, onClose }: { ticker: Ticker; onStored: () => void; onClose: () => void }) {
  const bitdrive = useBitwindowdClient(BitDriveService);
  const [mode, setMode] = useState<'text' | 'file'>('text');
  const [text, setText] = useState('');
  const [file, setFile] = useState<PickedFile | null>(null);
  const [fileError, setFileError] = useState<string | null>(null);
  const [storeError, setStoreError] = useState<string | null>(null);
  const [stored, setStored] = useState<string | null>(null);
  const [encrypt, setEncrypt] = useState(true);
  const [feeRate, setFeeRate] = useState('1');
  const [busy, setBusy] = useState(false);

  const pick = async (picked: File) => {
    setFileError(null);
    setStoreError(null);
    try {
      const read = await readPickedFile(picked);
      if ('error' in read) {
        setFileError(read.error);
        return;
      }
      setFile(read);
    } catch (err) {
      setFileError(`Error reading file: ${errorText(err)}`);
    }
  };
  const picker = useFilePicker((f) => void pick(f));
  const content = mode === 'file' ? { text: '', file } : { text, file: null };
  const ready = canStore(content.text, content.file, feeRate);

  const store = async () => {
    setBusy(true);
    setStoreError(null);
    setStored(null);
    try {
      const res = await bitdrive.storeFile({
        ...storeContent(content.text, content.file),
        encrypt,
        feeSatPerVbyte: BigInt(feeRate.trim()),
      });
      setText('');
      setFile(null);
      setStored(res.txid);
      onStored();
    } catch (err) {
      setStoreError(`Failed to store content: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Panel
      title="Store"
      onClose={onClose}
      busy={busy}
      footer={
        <>
          <FormError error={storeError} />
          {stored && <Note>{`Content stored on ${ticker.name}!`}</Note>}
          <Button label={`Store on ${ticker.name}`} loading={busy} onClick={ready ? () => void store() : null} />
        </>
      }
    >
      {picker.input}
      <div className="self-start pb-3.5">
        <PillTabs tabs={modes} selected={mode} onChange={setMode} />
      </div>
      {mode === 'file' ? (
        <>
          <Row
            icon="fileText"
            title={file ? file.name : 'Choose File'}
            subtitle={file ? fileSizeText(file.bytes.length) : 'No file selected'}
            trailing={file ? <FieldButton icon="x" label="Clear" onClick={() => setFile(null)} /> : undefined}
            onClick={file ? null : picker.open}
            dim={false}
          />
          <CardError error={fileError} />
        </>
      ) : (
        <Field
          value={text}
          onChange={(v) => {
            setText(v);
            setStoreError(null);
            setStored(null);
          }}
          placeholder="Write anything here..."
          lines={5}
          error={textError(text)}
        />
      )}
      <div className="h-1" />
      <SwitchRow title="Encrypt" subtitle="With the key of this wallet" value={encrypt} onChange={setEncrypt} />
      <div className="h-1" />
      <Field
        label={`Fee Rate (${ticker.subunitSingular}/vB)`}
        value={feeRate}
        onChange={(v) => {
          setFeeRate(v);
          setStoreError(null);
        }}
        placeholder="1"
        inputMode="numeric"
        trailing={
          <span className="flex gap-1">
            <FieldButton icon="arrowDown" label="Lower the Fee Rate" onClick={() => setFeeRate(stepFeeRate(feeRate, -1))} />
            <FieldButton icon="arrowUp" label="Raise the Fee Rate" onClick={() => setFeeRate(stepFeeRate(feeRate, 1))} />
          </span>
        }
      />
      <Note>{`The data stays on ${ticker.name} forever. Nobody can delete it.`}</Note>
    </Panel>
  );
}
