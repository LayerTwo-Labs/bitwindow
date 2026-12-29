'use client';

import { timestampDate } from '@bufbuild/protobuf/wkt';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { usePathname, useSearchParams } from 'next/navigation';
import { useEffect, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { copyIcon, copyLabel, useCopy } from '@/components/modern/copy';
import { useFilePicker } from '@/components/modern/file-pick';
import { ListCard, Panel, ToolPage } from '@/components/modern/page';
import { Action, ActionRow, Button, CardError, Empty, FactRow, FormError, GroupTitle, Note, Row, ValueRow } from '@/components/modern/parts';
import { TransactionDialog } from '@/components/transaction-dialog';
import { TxidRow } from '@/components/txid-row';
import { type FileTimestamp, MiscService } from '@/gen/misc/v1/misc_pb';
import { useAppRouter } from '@/lib/app-router';
import { formatDay, groupThousands, shortId } from '@/lib/format';
import { useSync } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';
import { awaitsBlock, confirmedAtText, fileSizeText, readPickedFile, showsConfirmations, statusLabel } from '@/lib/timestamps';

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

/** The line under a timestamp in the list. */
function subtitleOf(t: FileTimestamp): string {
  if (t.status === 'pending') {
    return 'Waits for a block';
  }
  return [
    ...(t.status !== 'confirmed' ? [statusLabel(t)] : []),
    ...(t.blockHeight !== undefined ? [`Block ${groupThousands(t.blockHeight)}`] : []),
    ...(t.confirmedAt ? [formatDay(timestampDate(t.confirmedAt))] : []),
  ].join(' · ');
}

const matches = (t: FileTimestamp, query: string) =>
  query === '' || [t.filename, t.fileHash, t.txid ?? ''].some((text) => text.toLowerCase().includes(query));

type Shown = { kind: 'timestamp'; id: bigint } | { kind: 'create' } | { kind: 'verify' };

/** The Timestamps page: the list of file timestamps, a new timestamp and a file check. */
export function TimestampsPage() {
  const timestamps = useTimestamps();
  const queryClient = useQueryClient();
  const router = useAppRouter();
  const path = usePathname();
  const params = useSearchParams();
  const [shown, setShown] = useState<Shown | null>(null);
  const [query, setQuery] = useState('');
  const [txid, setTxid] = useState<string | null>(null);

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
      setShown({ kind: 'create' });
      leaveCreate.current();
    }
  }, [createAsked]);

  const list = timestamps.data ?? [];
  const search = query.trim().toLowerCase();
  const rows = list.filter((t) => matches(t, search));
  const close = () => setShown(null);

  const onCreated = async (id: bigint) => {
    const res = await refetch();
    if (res.error) {
      throw res.error;
    }
    if (!res.data?.some((t) => t.id === id)) {
      throw new Error(`timestamp ${id} is not in the list`);
    }
    setShown({ kind: 'timestamp', id });
  };

  const panel =
    shown?.kind === 'timestamp' ? (
      <TimestampPanel
        key={`${shown.id}`}
        timestamp={list.find((t) => t.id === shown.id) ?? null}
        onExplorer={setTxid}
        onClose={close}
      />
    ) : shown?.kind === 'create' ? (
      <CreateTimestampPanel onCreated={onCreated} onClose={close} />
    ) : shown?.kind === 'verify' ? (
      <VerifyTimestampPanel onVerified={() => void queryClient.invalidateQueries({ queryKey: timestampsKey })} onClose={close} />
    ) : undefined;

  return (
    <ToolPage
      title="Timestamps"
      search={{ query, onQuery: setQuery, placeholder: 'Search filename, hash, transaction' }}
      panel={panel}
      phonePage={shown?.kind === 'timestamp'}
    >
      <ActionRow>
        <Action icon="clock" label="Timestamp File" onClick={() => setShown({ kind: 'create' })} />
        <Action icon="check" label="Verify File" onClick={() => setShown({ kind: 'verify' })} />
      </ActionRow>
      <ListCard
        title="File Timestamps"
        error={timestamps.error ? errorText(timestamps.error) : null}
        loading={timestamps.isPending ? 'Loading timestamps' : null}
        empty={search === '' ? 'No timestamps yet' : 'No timestamps match'}
      >
        {rows.map((t) => (
          <Row
            key={`${t.id}`}
            icon={t.status === 'failed' ? 'triangleAlert' : 'clock'}
            accent={awaitsBlock(t)}
            title={t.filename}
            subtitle={subtitleOf(t)}
            onClick={() => setShown(shown?.kind === 'timestamp' && shown.id === t.id ? null : { kind: 'timestamp', id: t.id })}
          />
        ))}
      </ListCard>
      {txid && <TransactionDialog txid={txid} onClose={() => setTxid(null)} />}
    </ToolPage>
  );
}

/** One timestamp: its status, block, hash and transaction. */
function TimestampPanel({
  timestamp: t,
  onExplorer,
  onClose,
}: {
  timestamp: FileTimestamp | null;
  onExplorer: (txid: string) => void;
  onClose: () => void;
}) {
  const { copy, error, copied } = useCopy();
  if (!t) {
    return (
      <Panel title="Timestamp Details" onClose={onClose}>
        <Empty>Timestamp not found</Empty>
      </Panel>
    );
  }
  const txid = t.txid;
  return (
    <Panel
      title={t.filename}
      onClose={onClose}
      footer={txid !== undefined && <Button label="View in Explorer" onClick={() => onExplorer(txid)} />}
    >
      <FactRow
        icon={t.status === 'confirmed' ? 'badgeCheck' : t.status === 'failed' ? 'triangleAlert' : 'clock'}
        title={t.status === 'confirmed' ? 'Timestamped' : t.status === 'confirming' ? 'Confirming' : statusLabel(t)}
        subtitle={t.status === 'pending' ? 'Waits for a block' : t.confirmedAt ? confirmedAtText(t.confirmedAt) : undefined}
      />
      {t.blockHeight !== undefined && <ValueRow label="Block" value={groupThousands(t.blockHeight)} />}
      {showsConfirmations(t) && <ValueRow label="Confirmations" value={`${t.confirmations}`} />}
      <ValueRow label="File Hash" value={shortId(t.fileHash)} title={t.fileHash} onClick={() => copy(t.fileHash)} />
      {txid !== undefined && (
        <TxidRow label="Transaction ID" txid={txid} />
      )}
      <GroupTitle>Other Actions</GroupTitle>
      <Row icon={copyIcon(copied === t.fileHash)} title={copyLabel(copied === t.fileHash, 'Copy Hash')} onClick={() => copy(t.fileHash)} />
      <CardError error={error} />
    </Panel>
  );
}

type PickedFile = { name: string; size: number; bytes: Uint8Array };

/** Selects a file and timestamps it. Then the page shows the new timestamp. */
function CreateTimestampPanel({ onCreated, onClose }: { onCreated: (id: bigint) => Promise<void>; onClose: () => void }) {
  const misc = useBitwindowdClient(MiscService);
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
  const picker = useFilePicker((f) => void pick(f));

  const submit = async () => {
    if (!file) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const created = await misc.timestampFile({ filename: file.name, fileData: file.bytes });
      await onCreated(created.id);
    } catch (err) {
      setError(errorText(err));
      setBusy(false);
    }
  };

  return (
    <Panel
      title="Timestamp a File"
      onClose={onClose}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <Button label="Timestamp File" loading={busy} onClick={file ? () => void submit() : null} />
        </>
      }
    >
      {picker.input}
      <Row
        icon="fileText"
        title={file ? file.name : 'Choose File'}
        subtitle={file ? fileSizeText(file.size) : 'No file selected'}
        onClick={picker.open}
      />
      <Note>{intro}</Note>
    </Panel>
  );
}

/** Checks if a file has a timestamp on the chain. */
function VerifyTimestampPanel({ onVerified, onClose }: { onVerified: () => void; onClose: () => void }) {
  const misc = useBitwindowdClient(MiscService);
  const [filename, setFilename] = useState<string | null>(null);
  const [found, setFound] = useState<FileTimestamp | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const { copy, error: copyError } = useCopy();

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
  const picker = useFilePicker((f) => void pick(f));
  const txid = found?.txid;

  return (
    <Panel
      title="Verify a Timestamp"
      onClose={onClose}
      footer={<Button label="Choose File" loading={busy} onClick={picker.open} />}
    >
      {picker.input}
      {!found && !error && <Note>{verifyIntro}</Note>}
      {found && (
        <>
          <FactRow
            icon="badgeCheck"
            title={found.filename}
            subtitle={found.confirmedAt ? `Timestamped ${confirmedAtText(found.confirmedAt)}` : 'Timestamped'}
          />
          {found.blockHeight !== undefined && <ValueRow label="Block" value={groupThousands(found.blockHeight)} />}
          {txid !== undefined && <ValueRow label="Transaction" value={shortId(txid)} title={txid} onClick={() => copy(txid)} />}
        </>
      )}
      {error && (
        <>
          {filename && <FactRow icon="triangleAlert" title={filename} />}
          <CardError error={error} />
        </>
      )}
      <CardError error={copyError} />
    </Panel>
  );
}
