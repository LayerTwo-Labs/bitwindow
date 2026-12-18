import { create, type MessageInitShape } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { TimestampsPage } from '@/components/timestamps';
import { encodeWalletPassword, walletPasswordHeader } from '@/components/wallet-password';
import { type FileTimestamp, FileTimestampSchema, MiscService } from '@/gen/misc/v1/misc_pb';
import { formatTime } from '@/lib/format';
import { RpcProvider } from '@/lib/rpc';
import { sha256 } from '@/lib/sha256';
import {
  awaitsBlock,
  confirmedAtText,
  fileSizeText,
  readPickedFile,
  shortHash,
  statusLabel,
  statusTone,
} from '@/lib/timestamps';

const nav = vi.hoisted(() => ({ params: new URLSearchParams(), replace: vi.fn() }));

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: nav.replace }),
  usePathname: () => '/timestamps',
  useSearchParams: () => nav.params,
}));

afterEach(() => {
  cleanup();
  nav.params = new URLSearchParams();
  nav.replace.mockClear();
});

const good = encodeWalletPassword('secret');
const hex = (bytes: Uint8Array) => Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
const blockTime = new Date(2026, 11, 18, 9, 5);

const stamp = (fields: MessageInitShape<typeof FileTimestampSchema>) =>
  create(FileTimestampSchema, {
    id: 1n,
    filename: 'a.txt',
    fileHash: 'ab'.repeat(32),
    status: 'confirming',
    ...fields,
  });

type Fake = { stamped: { filename: string; data: Uint8Array; header: string | null }[]; list: FileTimestamp[] };

function renderPage(list: FileTimestamp[] = []) {
  const fake: Fake = { stamped: [], list };
  const transport = createRouterTransport(({ service }) => {
    service(MiscService, {
      listTimestamps: () => ({ timestamps: fake.list }),
      timestampFile: (req, ctx) => {
        const header = ctx.requestHeader.get(walletPasswordHeader);
        fake.stamped.push({ filename: req.filename, data: req.fileData, header });
        if (header !== good) {
          throw new ConnectError('wrong wallet password', Code.PermissionDenied);
        }
        const id = BigInt(fake.list.length + 1);
        fake.list = [...fake.list, stamp({ id, filename: req.filename, fileHash: hex(sha256(req.fileData)) })];
        return { id, fileHash: hex(sha256(req.fileData)), txid: 'cd'.repeat(32) };
      },
      verifyTimestamp: (req) => {
        const found = fake.list.find((t) => t.fileHash === hex(sha256(req.fileData)) && t.status === 'confirmed');
        if (!found) {
          throw new ConnectError('no timestamp found for this file', Code.NotFound);
        }
        return { timestamp: found, message: 'File verified!' };
      },
    });
  });
  render(
    <RpcProvider transport={transport} bitwindowdTransport={transport}>
      <TimestampsPage />
    </RpcProvider>,
  );
  return fake;
}

function fileInput(dialog: HTMLElement): HTMLInputElement {
  const input = dialog.ownerDocument.querySelector<HTMLInputElement>('input[type=file]');
  if (!input) {
    throw new Error('no file input');
  }
  return input;
}

async function pick(dialog: HTMLElement, file: File) {
  await act(async () => {
    fireEvent.change(fileInput(dialog), { target: { files: [file] } });
  });
}

describe('timestamp helpers', () => {
  it('give the Flutter status labels and tones', () => {
    expect(statusLabel(stamp({ status: 'pending' }))).toBe('Pending');
    expect(statusLabel(stamp({ status: 'confirming', confirmations: 0 }))).toBe('Confirming (0)');
    expect(statusLabel(stamp({ status: 'confirmed', confirmations: 3 }))).toBe('Confirmed (3)');
    expect(statusLabel(stamp({ status: 'confirmed', confirmations: 0 }))).toBe('Confirmed');
    expect(statusLabel(stamp({ status: 'failed' }))).toBe('Failed');
    expect(statusLabel(stamp({ status: 'odd' }))).toBe('odd');
    expect(['pending', 'confirming', 'confirmed', 'failed', 'odd'].map(statusTone)).toEqual([
      'warning',
      'info',
      'success',
      'error',
      'neutral',
    ]);
    expect(awaitsBlock(stamp({ status: 'pending' }))).toBe(true);
    expect(awaitsBlock(stamp({ status: 'confirmed' }))).toBe(false);
  });

  it('shorten hashes, format sizes and block times', () => {
    expect(shortHash('0123456789abcdefghijklmnop')).toBe('0123456789...ghijklmnop');
    expect(shortHash('short')).toBe('short');
    expect(fileSizeText(512)).toBe('0.5 KB');
    expect(fileSizeText(1024 * 1024)).toBe('1.00 MB');
    expect(confirmedAtText(undefined)).toBe('-');
    expect(confirmedAtText(timestampFromDate(blockTime))).toBe(formatTime(blockTime));
  });

  it('read a file of 1MB and refuse a larger one', async () => {
    const ok = await readPickedFile(new File([new Uint8Array(1024 * 1024)], 'max.bin'));
    expect('bytes' in ok && ok.bytes.length).toBe(1024 * 1024);
    expect(await readPickedFile(new File([new Uint8Array(1024 * 1024 + 1)], 'big.bin'))).toEqual({
      error: 'File too large. Maximum size: 1MB',
    });
  });

  it('hash a known file as shasum -a 256 does', async () => {
    const read = await readPickedFile(new File(['hello from api\n'], 'api.txt'));
    if (!('bytes' in read)) {
      throw new Error(read.error);
    }
    expect(hex(sha256(read.bytes))).toBe('9bd31aa5439de6f0b5499cea109c38ddc8e0bcd146d9f7b06cef05778d14e79e');
  });
});

describe('TimestampsPage', () => {
  it('shows the empty state', async () => {
    renderPage();
    expect(await screen.findByText('No timestamps yet')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Verify a File' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Timestamp Your First File' })).toBeTruthy();
  });

  it('lists timestamps and opens the details', async () => {
    renderPage([
      stamp({
        id: 7n,
        filename: 'deed.pdf',
        fileHash: '0123456789abcdef'.repeat(4),
        status: 'confirmed',
        confirmations: 2,
        txid: 'ef'.repeat(32),
        blockHeight: 140n,
        confirmedAt: timestampFromDate(blockTime),
      }),
    ]);
    const table = await screen.findByRole('table', { name: 'File Timestamps' });
    const row = within(table).getByText('deed.pdf').closest('[role=row]') as HTMLElement;
    expect(row.textContent).toContain('0123456789...6789abcdef');
    expect(row.textContent).toContain('Confirmed (2)');
    expect(row.textContent).toContain('140');
    expect(row.textContent).toContain(formatTime(blockTime));

    fireEvent.click(row);
    expect(screen.getByRole('heading', { name: 'Timestamp Details' })).toBeTruthy();
    expect(screen.getByText('CONFIRMED')).toBeTruthy();
    expect(screen.getByText('0123456789abcdef'.repeat(4))).toBeTruthy();
    expect(screen.getByText('ef'.repeat(32))).toBeTruthy();
    expect(screen.getByText('Confirmations')).toBeTruthy();
  });

  it('timestamps a file with the wallet password and selects it', async () => {
    const fake = renderPage();
    fireEvent.click(await screen.findByRole('button', { name: 'Timestamp Your First File' }));
    const dialog = screen.getByRole('dialog', { name: 'Timestamp a File' });
    expect(within(dialog).getByText('No file selected')).toBeTruthy();
    expect((within(dialog).getByRole('button', { name: 'Timestamp File' }) as HTMLButtonElement).disabled).toBe(true);

    await pick(dialog, new File([new Uint8Array(1024 * 1024 + 1)], 'big.bin'));
    expect(within(dialog).getByRole('alert').textContent).toBe('File too large. Maximum size: 1MB');

    await pick(dialog, new File(['hello from api\n'], 'api.txt'));
    expect(within(dialog).getByText('api.txt')).toBeTruthy();
    expect(within(dialog).getByText('Size: 0.0 KB')).toBeTruthy();
    expect(within(dialog).queryByRole('alert')).toBeNull();

    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'nope' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Timestamp File' }));
    expect((await within(dialog).findByRole('alert')).textContent).toBe('wrong wallet password');

    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'secret' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Timestamp File' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());

    expect(fake.stamped.map((s) => s.header)).toEqual([encodeWalletPassword('nope'), good]);
    expect(new TextDecoder().decode(fake.stamped[1].data)).toBe('hello from api\n');
    expect(fake.stamped[1].filename).toBe('api.txt');
    expect(screen.getByRole('heading', { name: 'Timestamp Details' })).toBeTruthy();
    expect(screen.getByText('9bd31aa5439de6f0b5499cea109c38ddc8e0bcd146d9f7b06cef05778d14e79e')).toBeTruthy();
    expect(screen.getByText('CONFIRMING')).toBeTruthy();
  });

  it('verifies a file and reports a changed one', async () => {
    const content = 'signed contract\n';
    renderPage([
      stamp({
        filename: 'contract.txt',
        fileHash: hex(sha256(new TextEncoder().encode(content))),
        status: 'confirmed',
        confirmations: 1,
        txid: 'aa'.repeat(32),
        blockHeight: 201n,
        confirmedAt: timestampFromDate(blockTime),
      }),
    ]);
    fireEvent.click(await screen.findByRole('button', { name: 'Verify File' }));
    const dialog = screen.getByRole('dialog', { name: 'Verify a Timestamp' });

    await pick(dialog, new File([content], 'contract.txt'));
    expect(await within(dialog).findByText(`contract.txt was timestamped at ${formatTime(blockTime)}`)).toBeTruthy();
    expect(within(dialog).getByText('201')).toBeTruthy();
    expect(within(dialog).getByText('aa'.repeat(32))).toBeTruthy();

    await pick(dialog, new File([`${content}changed`], 'contract.txt'));
    expect((await within(dialog).findByRole('alert')).textContent).toBe('no timestamp found for this file');
    expect(within(dialog).getByText('contract.txt')).toBeTruthy();
    expect(within(dialog).queryByText(/was timestamped at/)).toBeNull();
  });

  it('opens a new timestamp from the menu link', async () => {
    nav.params = new URLSearchParams('create=1');
    renderPage();
    expect(await screen.findByRole('dialog', { name: 'Timestamp a File' })).toBeTruthy();
    expect(nav.replace).toHaveBeenCalledWith('/timestamps');
  });
});
