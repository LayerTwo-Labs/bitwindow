import { create, type MessageInitShape } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { TimestampsPage } from '@/components/timestamps';
import { type FileTimestamp, FileTimestampSchema, MiscService } from '@/gen/misc/v1/misc_pb';
import { formatDay, formatTime } from '@/lib/format';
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

type Fake = { stamped: { filename: string; data: Uint8Array }[]; list: FileTimestamp[] };

function renderPage(list: FileTimestamp[] = []) {
  const fake: Fake = { stamped: [], list };
  const transport = createRouterTransport(({ service }) => {
    service(MiscService, {
      listTimestamps: () => ({ timestamps: fake.list }),
      timestampFile: (req) => {
        fake.stamped.push({ filename: req.filename, data: req.fileData });
        if (fake.stamped.length === 1) {
          throw new ConnectError('insufficient funds', Code.Internal);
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

function fileInput(panel: HTMLElement): HTMLInputElement {
  const input = panel.ownerDocument.querySelector<HTMLInputElement>('input[type=file]');
  if (!input) {
    throw new Error('no file input');
  }
  return input;
}

async function pick(panel: HTMLElement, file: File) {
  await act(async () => {
    fireEvent.change(fileInput(panel), { target: { files: [file] } });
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
    expect(screen.getByRole('button', { name: 'Verify File' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Timestamp File' })).toBeTruthy();
  });

  it('lists timestamps, searches and opens the details', async () => {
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
      stamp({ id: 8n, filename: 'wait.txt', status: 'pending' }),
    ]);
    const list = await screen.findByRole('list', { name: 'File Timestamps' });
    await waitFor(() => expect(within(list).getAllByRole('listitem')).toHaveLength(2));
    const [deed, wait] = within(list).getAllByRole('listitem');
    expect(deed.textContent).toContain('deed.pdf');
    expect(deed.textContent).toContain(`Block 140 · ${formatDay(blockTime)}`);
    expect(wait.textContent).toContain('Waits for a block');

    fireEvent.click(within(deed).getByRole('button'));
    const panel = screen.getByRole('region', { name: 'deed.pdf' });
    expect(within(panel).getByText('Timestamped')).toBeTruthy();
    expect(within(panel).getByText(formatTime(blockTime))).toBeTruthy();
    expect(within(panel).getByTitle('0123456789abcdef'.repeat(4))).toBeTruthy();
    expect(within(panel).getByTitle('ef'.repeat(32))).toBeTruthy();
    expect(within(panel).getByText('Confirmations')).toBeTruthy();
    expect(within(panel).getByRole('button', { name: 'View in Explorer' })).toBeTruthy();
  });

  it('filters the list with the search', async () => {
    renderPage([stamp({ id: 1n, filename: 'deed.pdf' }), stamp({ id: 2n, filename: 'note.txt', fileHash: 'cd'.repeat(32) })]);
    const list = await screen.findByRole('list', { name: 'File Timestamps' });
    await waitFor(() => expect(within(list).getAllByRole('listitem')).toHaveLength(2));
    fireEvent.click(screen.getByRole('button', { name: 'Search' }));
    fireEvent.change(screen.getByPlaceholderText('Search filename, hash, transaction'), { target: { value: 'cdcd' } });
    await waitFor(() => expect(within(list).getAllByRole('listitem')).toHaveLength(1));
    expect(within(list).getByText('note.txt')).toBeTruthy();
    fireEvent.change(screen.getByPlaceholderText('Search filename, hash, transaction'), { target: { value: 'zzz' } });
    expect(await screen.findByText('No timestamps match')).toBeTruthy();
  });

  it('timestamps a file after a failed try and selects it', async () => {
    const fake = renderPage();
    await screen.findByText('No timestamps yet');
    fireEvent.click(screen.getByRole('button', { name: 'Timestamp File' }));
    const panel = screen.getByRole('region', { name: 'Timestamp a File' });
    expect(within(panel).getByText('No file selected')).toBeTruthy();
    expect(within(panel).getByRole('button', { name: 'Timestamp File' }).hasAttribute('disabled')).toBe(true);

    await pick(panel, new File([new Uint8Array(1024 * 1024 + 1)], 'big.bin'));
    expect(within(panel).getByRole('alert').textContent).toBe('File too large. Maximum size: 1MB');

    await pick(panel, new File(['hello from api\n'], 'api.txt'));
    expect(within(panel).getByText('api.txt')).toBeTruthy();
    expect(within(panel).getByText('0.0 KB')).toBeTruthy();
    expect(within(panel).queryByRole('alert')).toBeNull();

    fireEvent.click(within(panel).getByRole('button', { name: 'Timestamp File' }));
    expect((await within(panel).findByRole('alert')).textContent).toBe('Insufficient funds');

    fireEvent.click(within(panel).getByRole('button', { name: 'Timestamp File' }));
    const details = await screen.findByRole('region', { name: 'api.txt' });
    expect(screen.queryByRole('region', { name: 'Timestamp a File' })).toBeNull();

    expect(fake.stamped).toHaveLength(2);
    expect(new TextDecoder().decode(fake.stamped[1].data)).toBe('hello from api\n');
    expect(fake.stamped[1].filename).toBe('api.txt');
    expect(within(details).getByTitle('9bd31aa5439de6f0b5499cea109c38ddc8e0bcd146d9f7b06cef05778d14e79e')).toBeTruthy();
    expect(within(details).getByText('Confirming')).toBeTruthy();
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
    const panel = screen.getByRole('region', { name: 'Verify a Timestamp' });

    await pick(panel, new File([content], 'contract.txt'));
    expect(await within(panel).findByText(`Timestamped ${formatTime(blockTime)}`)).toBeTruthy();
    expect(within(panel).getByText('contract.txt')).toBeTruthy();
    expect(within(panel).getByText('201')).toBeTruthy();
    expect(within(panel).getByTitle('aa'.repeat(32))).toBeTruthy();

    await pick(panel, new File([`${content}changed`], 'contract.txt'));
    expect((await within(panel).findByRole('alert')).textContent).toBe('No timestamp found for this file');
    expect(within(panel).getByText('contract.txt')).toBeTruthy();
    expect(within(panel).queryByText(/^Timestamped /)).toBeNull();
  });

  it('opens a new timestamp from the menu link', async () => {
    nav.params = new URLSearchParams('create=1');
    renderPage();
    expect(await screen.findByRole('region', { name: 'Timestamp a File' })).toBeTruthy();
    expect(nav.replace).toHaveBeenCalledWith('/timestamps');
  });
});
