'use client';

import { useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { CopyRow, copyIcon, copyLabel, useCopy } from '@/components/modern/copy';
import { Field, Fields } from '@/components/modern/field';
import { ListCard, type MenuItem, Panel, ToolPage } from '@/components/modern/page';
import {
  Address,
  Button,
  CardError,
  FormError,
  IconCircle,
  Note,
  PillTabs,
  RoundButton,
  Row,
} from '@/components/modern/parts';
import { type AddressBookEntry, BitwindowdService, Direction } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import {
  addressBookKey,
  type BookSort,
  bookRows,
  entryName,
  importSummary,
  labelsFileName,
  useAddressBook,
} from '@/lib/address-book';
import { downloadFile } from '@/lib/csv';
import { useBitwindowdClient } from '@/lib/rpc';

/** The name of an entry in a row or a panel title. */
export function bookLabel(entry: AddressBookEntry): string {
  return entry.label === '' ? '(no label)' : entry.label;
}

const sortLabels: { column: BookSort['column']; label: string }[] = [
  { column: 'label', label: 'Label' },
  { column: 'address', label: 'Address' },
];

const bookTabs = [
  { id: 'send', label: 'Send' },
  { id: 'receive', label: 'Receive' },
] as const;

type BookTab = (typeof bookTabs)[number]['id'];

/** The panel of the address book page. */
type BookPanelState =
  | { kind: 'create' }
  | { kind: 'entry'; id: bigint }
  | { kind: 'edit'; id: bigint }
  | { kind: 'delete'; id: bigint }
  | { kind: 'import'; file: { name: string; text: string } };

/** The send and receive entries of the address book. */
export function AddressBookPage() {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const book = useAddressBook();
  const [tab, setTab] = useState<BookTab>('send');
  const [sort, setSort] = useState<BookSort>({ column: 'label', ascending: true });
  const [panel, setPanel] = useState<BookPanelState | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [labelsError, setLabelsError] = useState<string | null>(null);
  const fileInput = useRef<HTMLInputElement>(null);
  const sends = tab === 'send';
  const all = book.data ?? [];
  const rows = bookRows(all, sends ? Direction.SEND : Direction.RECEIVE, '', sort);
  const close = () => setPanel(null);

  const exportLabels = async () => {
    setNotice(null);
    setLabelsError(null);
    try {
      const { jsonl } = await bitwindowd.exportLabels({});
      if (jsonl === '') {
        setNotice('No labels to export');
        return;
      }
      downloadFile(labelsFileName(new Date()), jsonl, 'application/jsonl');
    } catch (err) {
      setLabelsError(`Export failed: ${errorText(err)}`);
    }
  };
  const readFile = async (file: File) => {
    setNotice(null);
    setLabelsError(null);
    try {
      setPanel({ kind: 'import', file: { name: file.name, text: await file.text() } });
    } catch (err) {
      setLabelsError(`Import failed: ${err instanceof Error ? err.message : String(err)}`);
    }
  };

  const filter: MenuItem[] = [
    ...sortLabels.map(({ column, label }) => ({
      label: column === sort.column ? `Sort by ${label} ${sort.ascending ? '↑' : '↓'}` : `Sort by ${label}`,
      checked: column === sort.column,
      onSelect: () => setSort({ column, ascending: column !== sort.column || !sort.ascending }),
    })),
    { label: 'Import', onSelect: () => fileInput.current?.click() },
    { label: 'Export', onSelect: () => void exportLabels() },
  ];

  const open = panel && panel.kind !== 'create' && panel.kind !== 'import' ? all.find((e) => e.id === panel.id) : undefined;
  const shown =
    panel?.kind === 'create' ? (
      <CreateEntryPanel onClose={close} />
    ) : panel?.kind === 'import' ? (
      <ImportLabelsPanel file={panel.file} onDone={setNotice} onClose={close} />
    ) : !open ? undefined : panel?.kind === 'edit' ? (
      <EditLabelPanel entry={open} onBack={() => setPanel({ kind: 'entry', id: open.id })} onClose={close} />
    ) : panel?.kind === 'delete' ? (
      <DeleteEntryPanel entry={open} onBack={() => setPanel({ kind: 'entry', id: open.id })} onClose={close} />
    ) : (
      <EntryPanel
        key={`${open.id}`}
        entry={open}
        onEdit={() => setPanel({ kind: 'edit', id: open.id })}
        onDelete={() => setPanel({ kind: 'delete', id: open.id })}
        onClose={close}
      />
    );

  return (
    <ToolPage
      title="Address Book"
      tabs={<PillTabs tabs={bookTabs} selected={tab} onChange={setTab} onCard={false} />}
      filter={filter}
      actions={sends && <RoundButton icon="plus" label="Add Address" onClick={() => setPanel({ kind: 'create' })} />}
      panel={shown}
    >
      <input
        ref={fileInput}
        type="file"
        accept=".jsonl"
        aria-label="Labels file"
        className="hidden"
        onChange={(e) => {
          const file = e.target.files?.[0];
          e.target.value = '';
          if (file) {
            void readFile(file);
          }
        }}
      />
      <ListCard
        title={sends ? 'Sending Addresses' : 'Receiving Addresses'}
        top={notice && <Note>{notice}</Note>}
        error={labelsError ?? (book.error ? errorText(book.error) : null)}
        loading={book.isPending ? 'Loading addresses' : null}
        empty="No addresses yet"
      >
        {rows.map((entry) => (
          <Row
            key={`${entry.id}`}
            icon="atSign"
            title={bookLabel(entry)}
            subtitle={entry.address}
            subtitleLines={2}
            onClick={() => setPanel({ kind: 'entry', id: entry.id })}
          />
        ))}
      </ListCard>
    </ToolPage>
  );
}

/** One address of the book: a copy, a new label, and its removal. */
function EntryPanel({
  entry,
  onEdit,
  onDelete,
  onClose,
}: {
  entry: AddressBookEntry;
  onEdit: () => void;
  onDelete: () => void;
  onClose: () => void;
}) {
  const { copy, error, copied } = useCopy();
  return (
    <Panel title={bookLabel(entry)} onClose={onClose}>
      <Address address={entry.address} />
      <div className="h-2" />
      <Row
        icon={copyIcon(copied === entry.address, 'iconCopy')}
        title={copyLabel(copied === entry.address, 'Copy Address')}
        trailing={<span />}
        onClick={() => copy(entry.address)}
      />
      <Row icon="iconPen" title="Edit Label" onClick={onEdit} />
      <Row
        leading={<IconCircle icon="iconDelete" className="[&>svg]:text-negative" />}
        title="Delete"
        titleClassName="text-negative"
        onClick={onDelete}
      />
      <CardError error={error} />
    </Panel>
  );
}

/** A change of the book. It closes when the change is saved, and shows why it failed. */
function FormPanel({
  title,
  text,
  action,
  destructive = false,
  ready = true,
  failed,
  run,
  onBack,
  onClose,
  children,
}: {
  title: string;
  text?: string;
  action: string;
  destructive?: boolean;
  /** False dims the action until each field has a text. */
  ready?: boolean;
  /** The start of the error text. */
  failed?: string;
  run: () => Promise<void>;
  onBack?: () => void;
  onClose: () => void;
  children?: ReactNode;
}) {
  const queryClient = useQueryClient();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const save = async () => {
    setBusy(true);
    setError(null);
    try {
      await run();
      await queryClient.invalidateQueries({ queryKey: addressBookKey });
      onClose();
    } catch (err) {
      setError(failed ? `${failed}: ${errorText(err)}` : errorText(err));
      setBusy(false);
    }
  };
  return (
    <Panel
      title={title}
      onBack={onBack}
      onClose={onClose}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <Button label={action} destructive={destructive} loading={busy} onClick={ready ? () => void save() : null} />
        </>
      }
    >
      {text && <p className="text-[16px] leading-[1.25] break-words">{text}</p>}
      {children && <Fields>{children}</Fields>}
    </Panel>
  );
}

function CreateEntryPanel({ onClose }: { onClose: () => void }) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const [address, setAddress] = useState('');
  const [label, setLabel] = useState('');
  return (
    <FormPanel
      title="New Sending Address"
      action="Create"
      ready={label !== '' && address !== ''}
      run={async () => {
        await bitwindowd.createAddressBookEntry({ label, address: address.trim(), direction: Direction.SEND });
      }}
      onClose={onClose}
    >
      <Field label="Address" value={address} onChange={setAddress} placeholder="Enter a Bitcoin address" autoFocus />
      <Field label="Label" value={label} onChange={setLabel} placeholder="Enter a label for this address" />
    </FormPanel>
  );
}

function EditLabelPanel({ entry, onBack, onClose }: { entry: AddressBookEntry; onBack: () => void; onClose: () => void }) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const [label, setLabel] = useState(entry.label);
  return (
    <FormPanel
      title="Edit Label"
      action="Update"
      ready={label !== ''}
      run={async () => {
        await bitwindowd.updateAddressBookEntry({ id: entry.id, label });
      }}
      onBack={onBack}
      onClose={onClose}
    >
      <Field label="Label" value={label} onChange={setLabel} placeholder="Enter a new label" autoFocus />
    </FormPanel>
  );
}

function DeleteEntryPanel({ entry, onBack, onClose }: { entry: AddressBookEntry; onBack: () => void; onClose: () => void }) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  return (
    <FormPanel
      title="Delete Address"
      text={`Are you sure you want to delete "${entryName(entry)}"?`}
      action="Delete"
      destructive
      run={async () => {
        await bitwindowd.deleteAddressBookEntry({ id: entry.id });
      }}
      onBack={onBack}
      onClose={onClose}
    />
  );
}

function ImportLabelsPanel({
  file,
  onDone,
  onClose,
}: {
  file: { name: string; text: string };
  onDone: (summary: string) => void;
  onClose: () => void;
}) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  return (
    <FormPanel
      title="Import Labels (BIP329)"
      text={file.name}
      action="Import"
      failed="Import failed"
      run={async () => {
        onDone(importSummary(await bitwindowd.importLabels({ jsonl: file.text })));
      }}
      onClose={onClose}
    />
  );
}

/** Saves address as a send entry. */
export function SaveToBookPanel({
  address,
  initialLabel = '',
  onBack,
  onClose,
}: {
  address: string;
  initialLabel?: string;
  onBack?: () => void;
  onClose: () => void;
}) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const [label, setLabel] = useState(initialLabel);
  return (
    <FormPanel
      title="Save to Address Book"
      action="Save"
      failed="Failed to save address"
      ready={label !== ''}
      run={async () => {
        await bitwindowd.createAddressBookEntry({ label, address, direction: Direction.SEND });
      }}
      onBack={onBack}
      onClose={onBack ?? onClose}
    >
      <CopyRow label="Address" value={address} lines={4} />
      <Field label="Label" value={label} onChange={setLabel} placeholder="Enter a label for this address" autoFocus />
    </FormPanel>
  );
}
