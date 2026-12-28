'use client';

import { Code, ConnectError } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { type CSSProperties, type ReactNode, useCallback, useEffect, useId, useRef, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { BookIcon, CopyIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { CopyRow, useCopy } from '@/components/modern/copy';
import { Field, Fields } from '@/components/modern/field';
import { ListCard, type MenuItem, Panel, ToolPage } from '@/components/modern/page';
import {
  Address,
  Button as ModernButton,
  CardError,
  FormError,
  IconCircle,
  Note,
  PillTabs,
  RoundButton,
  Row,
} from '@/components/modern/parts';
import { Button, FieldLabel, InlineError, TextInput, copyText, cx } from '@/components/ui';
import { type AddressBookEntry, BitwindowdService, Direction } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import {
  addressBookKey,
  type BookSort,
  bookRows,
  canSaveToBook,
  entryName,
  importSummary,
  labelsFileName,
  useAddressBook,
} from '@/lib/address-book';
import { downloadFile } from '@/lib/csv';
import { useBitwindowdClient } from '@/lib/rpc';

/** A form that sends one address book change. */
function BookDialog({
  title,
  subtitle,
  button,
  danger,
  disabled,
  failed,
  run,
  onClose,
  children,
}: {
  title: string;
  subtitle?: string;
  button: string;
  danger?: boolean;
  disabled?: boolean;
  failed?: string;
  run: () => Promise<void>;
  onClose: () => void;
  children?: ReactNode;
}) {
  const queryClient = useQueryClient();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const submit = async () => {
    if (disabled) {
      return;
    }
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
    <Dialog
      title={title}
      subtitle={subtitle}
      onClose={onClose}
      onSubmit={() => void submit()}
      closable={!busy}
      className="w-[440px]"
    >
      {children}
      <InlineError>{error}</InlineError>
      <Button type="submit" variant={danger ? 'danger' : 'primary'} busy={busy} disabled={disabled} className="w-full">
        {button}
      </Button>
    </Dialog>
  );
}

function DialogField({ label, children }: { label: string; children: (id: string) => ReactNode }) {
  const id = useId();
  return (
    <div>
      <FieldLabel htmlFor={id}>{label}</FieldLabel>
      {children(id)}
    </div>
  );
}

/** The dialog that saves address as a send entry. */
export function SaveToBookDialog({ address, onClose }: { address: string; onClose: () => void }) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const [label, setLabel] = useState('');
  return (
    <BookDialog
      title="Save to Address Book"
      button="Save"
      failed="Failed to save address"
      disabled={label === ''}
      run={async () => {
        await bitwindowd.createAddressBookEntry({ label, address, direction: Direction.SEND });
      }}
      onClose={onClose}
    >
      <DialogField label="Address">
        {(id) => (
          <TextInput
            id={id}
            readOnly
            value={address}
            trailing={
              <button
                type="button"
                aria-label="Copy address"
                className="text-ink-2 hover:text-ink"
                onClick={() => void copyText(address)}
              >
                <CopyIcon size={14} />
              </button>
            }
          />
        )}
      </DialogField>
      <DialogField label="Label">
        {(id) => (
          <TextInput
            id={id}
            autoFocus
            value={label}
            onChange={(e) => setLabel(e.target.value)}
            placeholder="Enter a label for this address"
          />
        )}
      </DialogField>
    </BookDialog>
  );
}

/** The dialog that sets the label of a wallet address. */
export const paymentCodeLabel = 'BIP47 Payment Code';

/** The payment code when the book has no receive entry for it yet, else an empty string. */
export function missingPaymentCode(entries: AddressBookEntry[], paymentCode: string): string {
  return paymentCode && !entries.some((e) => e.direction === Direction.RECEIVE && e.address === paymentCode)
    ? paymentCode
    : '';
}

/** Saves the label of a receive address. A paymentCode gets its own book entry. */
export function ReceiveLabelDialog({
  address,
  label: current,
  initial = current,
  paymentCode = '',
  onSaved,
  onClose,
}: {
  address: string;
  label: string;
  initial?: string;
  paymentCode?: string;
  onSaved?: (label: string) => void;
  onClose: () => void;
}) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const [label, setLabel] = useState(initial);
  return (
    <BookDialog
      title={current ? 'Edit Label' : 'Add Label'}
      subtitle={`${current ? 'Update the' : 'Set a'} label and click Save when you're done`}
      button="Save"
      run={async () => {
        await bitwindowd.createAddressBookEntry({ label, address, direction: Direction.RECEIVE });
        onSaved?.(label);
        if (paymentCode) {
          try {
            await bitwindowd.createAddressBookEntry({ label: paymentCodeLabel, address: paymentCode, direction: Direction.RECEIVE });
          } catch (err) {
            // A same-seed wallet already holds the payment code.
            if (ConnectError.from(err).code !== Code.FailedPrecondition) {
              throw err;
            }
          }
        }
      }}
      onClose={onClose}
    >
      <DialogField label="Label">
        {(id) => <TextInput id={id} autoFocus value={label} onChange={(e) => setLabel(e.target.value)} />}
      </DialogField>
    </BookDialog>
  );
}

const popoverClass =
  'fixed z-50 max-h-[calc(100dvh-5rem)] overflow-y-auto rounded-card border border-line bg-surface py-1 shadow-[0_4px_16px_rgba(0,0,0,0.08)]';
const itemClass =
  'flex w-full items-center px-3 py-[7px] text-left text-[13px] enabled:hover:bg-canvas disabled:text-ink-2';

/** The book icon in an address field. It picks a send entry, or saves address as one. */
export function AddressBookButton({
  entries,
  address,
  onPick,
  onSave,
}: {
  entries: AddressBookEntry[];
  address: string;
  onPick: (entry: AddressBookEntry) => void;
  onSave: () => void;
}) {
  const [open, setOpen] = useState<'menu' | 'book' | null>(null);
  const [anchor, setAnchor] = useState({ top: 0, right: 0 });
  const button = useRef<HTMLButtonElement>(null);
  const popover = useRef<HTMLDivElement>(null);
  const measure = useCallback(() => {
    const rect = button.current?.getBoundingClientRect();
    if (rect) {
      setAnchor({ top: rect.bottom + 4, right: rect.right });
    }
  }, []);
  useEffect(() => {
    if (!open) {
      return;
    }
    const close = () => setOpen(null);
    const onDown = (e: MouseEvent) => {
      const target = e.target as Node;
      if (!popover.current?.contains(target) && !button.current?.contains(target)) {
        close();
      }
    };
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && close();
    const onMove = (e: Event) => !popover.current?.contains(e.target as Node) && measure();
    document.addEventListener('mousedown', onDown);
    document.addEventListener('keydown', onKey);
    document.addEventListener('scroll', onMove, true);
    window.addEventListener('resize', onMove);
    return () => {
      document.removeEventListener('mousedown', onDown);
      document.removeEventListener('keydown', onKey);
      document.removeEventListener('scroll', onMove, true);
      window.removeEventListener('resize', onMove);
    };
  }, [open, measure]);

  const toggle = () => {
    if (open) {
      setOpen(null);
      return;
    }
    measure();
    setOpen('menu');
  };
  const place = (width: number): CSSProperties => {
    const shown = Math.min(width, window.innerWidth - 32);
    return {
      top: anchor.top,
      width: shown,
      left: Math.max(16, Math.min(anchor.right, window.innerWidth - 16) - shown),
    };
  };
  const pick = (entry: AddressBookEntry) => {
    setOpen(null);
    onPick(entry);
  };

  return (
    <>
      <button
        ref={button}
        type="button"
        aria-label="Address book"
        title="Address book"
        aria-expanded={open !== null}
        className="flex h-8 w-8 shrink-0 items-center justify-center rounded-control text-ink hover:bg-canvas"
        onClick={toggle}
      >
        <BookIcon size={16} />
      </button>
      {open === 'menu' && (
        <div ref={popover} role="menu" style={place(200)} className={popoverClass}>
          <button type="button" role="menuitem" className={itemClass} onClick={() => setOpen('book')}>
            Pick from address book
          </button>
          <button
            type="button"
            role="menuitem"
            disabled={!canSaveToBook(entries, address)}
            className={itemClass}
            onClick={() => {
              setOpen(null);
              onSave();
            }}
          >
            Save to address book
          </button>
        </div>
      )}
      {open === 'book' && (
        <div
          ref={popover}
          role="menu"
          aria-label="Address Book"
          style={place(380)}
          className={popoverClass}
        >
          <div className="px-3 pt-1 pb-[7px] text-[12px] font-semibold text-ink-2">Address Book</div>
          {entries.length === 0 ? (
            <button type="button" role="menuitem" disabled className={itemClass}>
              No Addresses Saved
            </button>
          ) : (
            entries.map((entry) => (
              <button
                key={`${entry.id}`}
                type="button"
                role="menuitem"
                className={cx(itemClass, 'flex-col items-start')}
                onClick={() => pick(entry)}
              >
                <span className="w-full truncate font-semibold">{entry.label}</span>
                <span className="w-full truncate text-[12px] text-ink-2">{entry.address}</span>
              </button>
            ))
          )}
        </div>
      )}
    </>
  );
}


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
  const { copy, error } = useCopy();
  return (
    <Panel title={bookLabel(entry)} onClose={onClose}>
      <Address address={entry.address} />
      <div className="h-2" />
      <Row icon="iconCopy" title="Copy Address" trailing={<span />} onClick={() => copy(entry.address)} />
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
          <ModernButton label={action} destructive={destructive} loading={busy} onClick={ready ? () => void save() : null} />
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
