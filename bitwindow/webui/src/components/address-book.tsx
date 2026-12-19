'use client';

import { Code, ConnectError } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { type CSSProperties, type ReactNode, useCallback, useEffect, useId, useRef, useState } from 'react';
import { type Column, DataTable } from '@/components/data-table';
import { Dialog } from '@/components/dialog';
import { BookIcon, CopyIcon, SearchIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { Button, Card, DotsMenu, FieldLabel, InlineError, RowMenu, TextInput, copyText, cx } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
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
import { usePhone } from '@/lib/phone';
import { useBitwindowdClient } from '@/lib/rpc';

type CallOptions = { headers?: Record<string, string> };

/** A form that sends one address book change with the wallet password. */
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
  run: (options: CallOptions) => Promise<void>;
  onClose: () => void;
  children?: ReactNode;
}) {
  const queryClient = useQueryClient();
  const walletPassword = useWalletPassword(useId());
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const submit = async () => {
    if (disabled) {
      return;
    }
    const options = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      await run(options);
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
      {walletPassword.field}
      <InlineError>{error}</InlineError>
      <Button type="submit" variant={danger ? 'danger' : 'primary'} busy={busy} disabled={disabled} className="w-full">
        {button}
      </Button>
    </Dialog>
  );
}

function Field({ label, children }: { label: string; children: (id: string) => ReactNode }) {
  const id = useId();
  return (
    <div>
      <FieldLabel htmlFor={id}>{label}</FieldLabel>
      {children(id)}
    </div>
  );
}

function CreateEntryDialog({ direction, onClose }: { direction: Direction; onClose: () => void }) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const [address, setAddress] = useState('');
  const [label, setLabel] = useState('');
  return (
    <BookDialog
      title={direction === Direction.SEND ? 'New Sending Address' : 'New Receiving Address'}
      button="Create"
      disabled={label === '' || address === ''}
      run={async (options) => {
        await bitwindowd.createAddressBookEntry({ label, address: address.trim(), direction }, options);
      }}
      onClose={onClose}
    >
      <Field label="Address">
        {(id) => (
          <TextInput
            id={id}
            autoFocus
            value={address}
            onChange={(e) => setAddress(e.target.value)}
            placeholder="Enter a Bitcoin address"
          />
        )}
      </Field>
      <Field label="Label">
        {(id) => (
          <TextInput
            id={id}
            value={label}
            onChange={(e) => setLabel(e.target.value)}
            placeholder="Enter a label for this address"
          />
        )}
      </Field>
    </BookDialog>
  );
}

function EditLabelDialog({ entry, onClose }: { entry: AddressBookEntry; onClose: () => void }) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const [label, setLabel] = useState(entry.label);
  return (
    <BookDialog
      title="Edit Label"
      button="Update"
      disabled={label === ''}
      run={async (options) => {
        await bitwindowd.updateAddressBookEntry({ id: entry.id, label }, options);
      }}
      onClose={onClose}
    >
      <Field label="Label">
        {(id) => (
          <TextInput
            id={id}
            autoFocus
            value={label}
            onChange={(e) => setLabel(e.target.value)}
            placeholder="Enter a new label"
          />
        )}
      </Field>
    </BookDialog>
  );
}

function DeleteEntryDialog({ entry, onClose }: { entry: AddressBookEntry; onClose: () => void }) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  return (
    <BookDialog
      title="Delete Address"
      button="Delete"
      danger
      run={async (options) => {
        await bitwindowd.deleteAddressBookEntry({ id: entry.id }, options);
      }}
      onClose={onClose}
    >
      <p className="text-[13px] break-all text-ink-2">{`Are you sure you want to delete "${entryName(entry)}"?`}</p>
    </BookDialog>
  );
}

function ImportLabelsDialog({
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
    <BookDialog
      title="Import Labels (BIP329)"
      button="Import"
      failed="Import failed"
      run={async (options) => {
        onDone(importSummary(await bitwindowd.importLabels({ jsonl: file.text }, options)));
      }}
      onClose={onClose}
    >
      <p className="text-[13px] break-all">{file.name}</p>
    </BookDialog>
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
      run={async (options) => {
        await bitwindowd.createAddressBookEntry({ label, address, direction: Direction.SEND }, options);
      }}
      onClose={onClose}
    >
      <Field label="Address">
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
      </Field>
      <Field label="Label">
        {(id) => (
          <TextInput
            id={id}
            autoFocus
            value={label}
            onChange={(e) => setLabel(e.target.value)}
            placeholder="Enter a label for this address"
          />
        )}
      </Field>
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

/** Saves the label of a receive address. A paymentCode gets its book entry with the same wallet password. */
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
      run={async (options) => {
        await bitwindowd.createAddressBookEntry({ label, address, direction: Direction.RECEIVE }, options);
        onSaved?.(label);
        if (paymentCode) {
          try {
            await bitwindowd.createAddressBookEntry(
              { label: paymentCodeLabel, address: paymentCode, direction: Direction.RECEIVE },
              options,
            );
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
      <Field label="Label">
        {(id) => <TextInput id={id} autoFocus value={label} onChange={(e) => setLabel(e.target.value)} />}
      </Field>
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

type BookDialogState =
  | { kind: 'create' }
  | { kind: 'edit'; entry: AddressBookEntry }
  | { kind: 'delete'; entry: AddressBookEntry }
  | { kind: 'import'; file: { name: string; text: string } };

const tabs = [
  { direction: Direction.SEND, label: 'Send', title: 'Sending Addresses' },
  { direction: Direction.RECEIVE, label: 'Receive', title: 'Receiving Addresses' },
];

/** The send and receive entries of the address book. */
export function AddressBookPage() {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const book = useAddressBook();
  const phone = usePhone();
  const [direction, setDirection] = useState(Direction.SEND);
  const [search, setSearch] = useState('');
  const [dialog, setDialog] = useState<BookDialogState | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [labelsError, setLabelsError] = useState<string | null>(null);
  const fileInput = useRef<HTMLInputElement>(null);
  const tab = tabs.find((t) => t.direction === direction) ?? tabs[0];
  const sort: BookSort = { column: 'label', ascending: true };
  const all = book.data ?? [];
  const rows = bookRows(all, direction, search, sort);
  const hasRows = all.some((e) => e.direction === direction);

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
      setDialog({ kind: 'import', file: { name: file.name, text: await file.text() } });
    } catch (err) {
      setLabelsError(`Import failed: ${err instanceof Error ? err.message : String(err)}`);
    }
  };

  const menu = (entry: AddressBookEntry) => [
    { label: 'Copy address', onSelect: () => void copyText(entry.address) },
    { label: 'Edit Label', onSelect: () => setDialog({ kind: 'edit', entry }) },
    { label: 'Delete', onSelect: () => setDialog({ kind: 'delete', entry }) },
  ];
  const labelCell = (entry: AddressBookEntry) =>
    entry.label === '' ? <span className="text-ink-2 italic">(no label)</span> : entry.label;
  const empty = hasRows ? 'No address matches' : 'No addresses yet';
  const columns: Column<AddressBookEntry>[] = [
    {
      key: 'label',
      label: 'Label',
      width: 'minmax(0,1fr)',
      cell: (e) => <span title={e.label}>{labelCell(e)}</span>,
      sort: (e) => e.label,
    },
    {
      key: 'address',
      label: 'Address',
      width: 'minmax(0,2fr)',
      cell: (e) => <span title={e.address}>{e.address}</span>,
      sort: (e) => e.address,
    },
  ];

  return (
    <div className="flex min-h-0 flex-1 flex-col gap-3">
      <h1 className="text-[20px] font-semibold">Address Book</h1>
      <div role="tablist" className="flex shrink-0 self-start rounded-card bg-sunken p-[3px]">
        {tabs.map((t) => (
          <button
            key={t.label}
            type="button"
            role="tab"
            aria-selected={t.direction === direction}
            onClick={() => setDirection(t.direction)}
            className={cx(
              'flex h-[27px] items-center rounded-control px-3 text-[14px]',
              t.direction === direction ? 'bg-surface font-semibold text-ink' : 'text-ink-2 hover:text-ink',
            )}
          >
            {t.label}
          </button>
        ))}
      </div>
      <Card className="flex min-h-0 flex-1 flex-col">
        <div className="flex flex-wrap items-center gap-2 px-4 pt-[14px] pb-[10px]">
          <h2 className="flex-1 text-[16px] font-semibold">{tab.title}</h2>
          <label className="order-last flex h-8 w-full items-center gap-2 rounded-control bg-sunken px-[10px] text-ink-2 sm:order-none sm:w-[220px]">
            <SearchIcon size={14} />
            <input
              aria-label="Search addresses"
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              placeholder="Search address or label"
              spellCheck={false}
              className="min-w-0 flex-1 bg-transparent text-[16px] text-ink outline-none sm:text-[13px]"
            />
          </label>
          {direction === Direction.SEND && (
            <Button className="h-8 px-3" onClick={() => setDialog({ kind: 'create' })}>
              Add Address
            </Button>
          )}
          <DotsMenu
            label="Address book menu"
            items={[
              { label: 'Import', onSelect: () => fileInput.current?.click() },
              { label: 'Export', onSelect: () => void exportLabels() },
            ]}
          />
        </div>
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
        {(notice || labelsError || book.error) && (
          <div className="flex flex-col gap-1 px-4 pb-2">
            {notice && (
              <div role="status" className="text-[13px] text-ink-2">
                {notice}
              </div>
            )}
            <InlineError>{labelsError}</InlineError>
            <InlineError>{book.error ? errorText(book.error) : null}</InlineError>
          </div>
        )}
        {book.isPending ? (
          <div className="px-[18px] py-4 text-[13px] text-ink-2">Loading addresses</div>
        ) : phone ? (
          <ul aria-label={tab.title} className="flex min-h-0 flex-1 flex-col overflow-auto px-4 pb-2">
            {rows.length === 0 ? (
              <li className="py-4 text-[13px] text-ink-2">{empty}</li>
            ) : (
              rows.map((entry) => (
                <li key={`${entry.id}`} className="flex shrink-0 items-center gap-2 border-b border-sunken py-[10px]">
                  <div className="flex min-w-0 flex-1 flex-col gap-0.5">
                    <span className="truncate text-[13px] font-semibold">{labelCell(entry)}</span>
                    <span className="truncate text-[12px] text-ink-2">{entry.address}</span>
                  </div>
                  <RowMenu label="Row menu" items={menu(entry)} />
                </li>
              ))
            )}
          </ul>
        ) : (
          <DataTable
            label={tab.title}
            columns={columns}
            rows={rows}
            rowId={(e) => `${e.id}`}
            empty={empty}
            initialSort={sort}
            menu={menu}
            fit
            className="mx-2 pb-2"
          />
        )}
      </Card>
      {dialog?.kind === 'create' && <CreateEntryDialog direction={direction} onClose={() => setDialog(null)} />}
      {dialog?.kind === 'edit' && <EditLabelDialog entry={dialog.entry} onClose={() => setDialog(null)} />}
      {dialog?.kind === 'delete' && <DeleteEntryDialog entry={dialog.entry} onClose={() => setDialog(null)} />}
      {dialog?.kind === 'import' && (
        <ImportLabelsDialog file={dialog.file} onDone={setNotice} onClose={() => setDialog(null)} />
      )}
    </div>
  );
}
