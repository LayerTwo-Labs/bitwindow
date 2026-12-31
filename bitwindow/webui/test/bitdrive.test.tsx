import { create } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { createRouterTransport } from '@connectrpc/connect';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { BitDrivePage } from '@/components/bitdrive';
import { type BitDriveFile, BitDriveFileSchema, BitDriveService, type PendingFile } from '@/gen/bitdrive/v1/bitdrive_pb';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import {
  canStore,
  fileDate,
  fileSizeError,
  fileSizeText,
  maxContentBytes,
  mimeTypeFor,
  newestFirst,
  parseFeeRate,
  readPickedFile,
  stepFeeRate,
  storeContent,
  textError,
  textSizeError,
} from '@/lib/bitdrive';
import { formatDay } from '@/lib/format';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/bitdrive',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
});

const day = (d: number) => new Date(2026, 11, d, 9, 0);

const file = (id: bigint, name: string, created: Date | null, size = 12n) =>
  create(BitDriveFileSchema, {
    id,
    filename: name,
    fileType: 'txt',
    sizeBytes: size,
    txid: `${id}`.repeat(64).slice(0, 64),
    timestamp: 1_797_000_000,
    createdAt: created ? timestampFromDate(created) : undefined,
  });

type Stored = { content: Uint8Array; filename: string; mimeType: string; encrypt: boolean; fee: bigint };

type Fake = {
  stored: Stored[];
  files: BitDriveFile[];
  pending: PendingFile[];
  contents: Map<bigint, Uint8Array>;
  downloads: number;
  gets: number;
  scans: number;
  opens: number;
  tip: (hash: string) => void;
};

function renderPage(fake: Partial<Fake> = {}) {
  const tips: string[] = [];
  let wake = () => {};
  const state: Fake = {
    stored: [],
    files: [],
    pending: [],
    contents: new Map(),
    downloads: 0,
    gets: 0,
    scans: 0,
    opens: 0,
    tip: (hash) => {
      tips.push(hash);
      wake();
    },
    ...fake,
  };
  const transport = createRouterTransport(({ service }) => {
    service(BitDriveService, {
      listFiles: () => ({ files: state.files }),
      scanForFiles: () => {
        state.scans += 1;
        return { pendingFiles: state.pending, totalScanned: state.pending.length };
      },
      storeFile: (req) => {
        state.stored.push({
          content: req.content,
          filename: req.filename,
          mimeType: req.mimeType,
          encrypt: req.encrypt,
          fee: req.feeSatPerVbyte,
        });
        return { txid: 'ab'.repeat(32), fileType: 'txt', encrypted: req.encrypt };
      },
      downloadPendingFiles: () => {
        state.downloads += 1;
        const count = state.pending.length;
        state.files = [...state.files, ...state.pending.map((p, i) => file(BigInt(100 + i), p.filename, day(17)))];
        state.pending = [];
        return { downloadedCount: count, failedCount: 0 };
      },
      getBitdriveDir: () => ({ path: '/data/bitdrive' }),
      openBitdriveDir: () => {
        state.opens += 1;
        return {};
      },
      getFile: (req) => {
        state.gets += 1;
        return { file: state.files.find((f) => f.id === req.id), content: state.contents.get(req.id) ?? new Uint8Array() };
      },
    });
    service(BitwindowdService, {
      watchSyncInfo: async function* () {
        yield { info: { tipBlockHash: 'a' } };
        while (true) {
          const hash = tips.shift();
          if (hash === undefined) {
            await new Promise<void>((resolve) => {
              wake = resolve;
            });
          } else {
            yield { info: { tipBlockHash: hash } };
          }
        }
      },
    });
  });
  render(
    <RpcProvider transport={transport} bitwindowdTransport={transport}>
      <BitDrivePage />
    </RpcProvider>,
  );
  return state;
}

async function pick(f: File) {
  const input = document.querySelector<HTMLInputElement>('input[type=file]');
  if (!input) {
    throw new Error('no file input');
  }
  await act(async () => {
    fireEvent.change(input, { target: { files: [f] } });
  });
}

const press = (name: string) => fireEvent.click(screen.getByRole('button', { name }));

describe('bitdrive helpers', () => {
  it('format sizes like BitWindow', () => {
    expect(fileSizeText(512)).toBe('512 B');
    expect(fileSizeText(1536)).toBe('1.5 KB');
    expect(fileSizeText(1024 * 1024)).toBe('1.0 MB');
  });

  it('read fee rates and step them', () => {
    expect(parseFeeRate('3')).toBe(3);
    expect(parseFeeRate(' 2 ')).toBe(2);
    expect(parseFeeRate('0')).toBeNull();
    expect(parseFeeRate('1.5')).toBeNull();
    expect(parseFeeRate('')).toBeNull();
    expect(stepFeeRate('1', -1)).toBe('1');
    expect(stepFeeRate('4', 1)).toBe('5');
    expect(stepFeeRate('x', 1)).toBe('2');
  });

  it('give the store fields, and refuse content over 1 MB', async () => {
    expect(storeContent('hi', null)).toEqual({ content: new TextEncoder().encode('hi'), filename: 'text.txt', mimeType: 'text/plain' });
    const picked = { name: 'a.png', bytes: new Uint8Array([1, 2]) };
    expect(storeContent('', picked)).toEqual({ content: picked.bytes, filename: 'a.png', mimeType: 'application/png' });
    expect(mimeTypeFor('noext')).toBe('application/octet-stream');
    expect(textError('x'.repeat(maxContentBytes + 1))).toBe(textSizeError);
    expect(textError('x')).toBeNull();
    expect(canStore('', null, '1')).toBe(false);
    expect(canStore('x', null, '0')).toBe(false);
    expect(canStore('', picked, '1')).toBe(true);
    expect(await readPickedFile(new File([new Uint8Array(maxContentBytes + 1)], 'big.bin'))).toEqual({ error: fileSizeError });
  });

  it('sort files newest first and name the subtitle', () => {
    const files = [file(1n, 'old', day(1)), file(2n, 'none', null), file(3n, 'new', day(9))];
    expect(newestFirst(files).map((f) => f.filename)).toEqual(['new', 'old', 'none']);
    expect(fileDate(files[1]).getTime()).toBe(1_797_000_000_000);
  });
});

describe('BitDrivePage', () => {
  it('opens the BitDrive folder on the node host', async () => {
    const fake = renderPage();
    fireEvent.click(await screen.findByRole('button', { name: 'Open Folder' }));
    await waitFor(() => expect(fake.opens).toBe(1));
  });

  it('stores text', async () => {
    const fake = renderPage();
    press('Store');
    const panel = screen.getByRole('region', { name: 'Store' });
    expect(within(panel).getByRole('button', { name: /^Store on / }).hasAttribute('disabled')).toBe(true);
    fireEvent.change(within(panel).getByPlaceholderText('Write anything here...'), { target: { value: 'hello chain' } });
    fireEvent.click(within(panel).getByRole('button', { name: /^Store on / }));
    expect(await within(panel).findByText(/^Content stored on .*!$/)).toBeTruthy();
    expect(fake.stored).toHaveLength(1);
    const sent = fake.stored[0];
    expect(new TextDecoder().decode(sent.content)).toBe('hello chain');
    expect([sent.filename, sent.mimeType, sent.encrypt, sent.fee]).toEqual(['text.txt', 'text/plain', true, 1n]);
    expect(within(panel).getByPlaceholderText<HTMLTextAreaElement>('Write anything here...').value).toBe('');
  });

  it('stores a picked file with the advanced settings', async () => {
    const fake = renderPage();
    press('Store');
    const panel = screen.getByRole('region', { name: 'Store' });
    fireEvent.click(within(panel).getByRole('tab', { name: /^File/ }));
    expect(within(panel).getByText('No file selected')).toBeTruthy();
    await pick(new File([new Uint8Array(maxContentBytes + 1)], 'big.bin'));
    expect(within(panel).getByText(fileSizeError)).toBeTruthy();

    await pick(new File([new Uint8Array([0, 255, 7])], 'photo.png'));
    expect(within(panel).getByText('photo.png')).toBeTruthy();

    fireEvent.click(within(within(panel).getByRole('switch', { name: 'Encrypt' })).getByRole('button'));
    expect(within(panel).getByRole('switch', { name: 'Encrypt' }).getAttribute('aria-checked')).toBe('false');
    fireEvent.click(within(panel).getByRole('button', { name: 'Raise the Fee Rate' }));
    fireEvent.click(within(panel).getByRole('button', { name: 'Raise the Fee Rate' }));
    fireEvent.click(within(panel).getByRole('button', { name: 'Lower the Fee Rate' }));
    const fee = within(panel).getByLabelText<HTMLInputElement>(/^Fee Rate/);
    expect(fee.value).toBe('2');
    fireEvent.change(fee, { target: { value: '0' } });
    expect(within(panel).getByRole('button', { name: /^Store on / }).hasAttribute('disabled')).toBe(true);
    fireEvent.change(fee, { target: { value: '2' } });

    fireEvent.click(within(panel).getByRole('button', { name: /^Store on / }));
    await within(panel).findByText(/^Content stored on .*!$/);
    const sent = fake.stored[0];
    expect(Array.from(sent.content)).toEqual([0, 255, 7]);
    expect([sent.filename, sent.mimeType, sent.encrypt, sent.fee]).toEqual(['photo.png', 'application/png', false, 2n]);
  });

  it('lists files, downloads the pending ones and saves a file', async () => {
    const created = vi.fn((_blob: Blob) => 'blob:x');
    URL.createObjectURL = created as unknown as typeof URL.createObjectURL;
    URL.revokeObjectURL = vi.fn();
    const click = vi.spyOn(HTMLAnchorElement.prototype, 'click').mockImplementation(() => {});
    const fake = renderPage({
      files: [file(1n, 'old.txt', day(1)), file(2n, 'new.txt', day(9), 2048n)],
      pending: [
        {
          $typeName: 'bitdrive.v1.PendingFile',
          txid: 'ef'.repeat(32),
          encrypted: true,
          timestamp: 1,
          fileType: 'txt',
          filename: 'pending.txt',
        },
      ],
      contents: new Map([[2n, new Uint8Array([9, 8, 7])]]),
    });
    const list = await screen.findByRole('list', { name: 'My Files' });
    await waitFor(() => expect(within(list).getAllByRole('listitem')).toHaveLength(3));
    const rows = within(list).getAllByRole('listitem');
    expect(rows[0].textContent).toContain('pending.txt');
    expect(rows[0].textContent).toContain('Not downloaded');
    expect(rows[1].textContent).toContain('new.txt');
    expect(rows[1].textContent).toContain(formatDay(day(9)));
    expect(rows[1].textContent).toContain('2.0 KB');

    press('Download All');
    await waitFor(() => expect(fake.downloads).toBe(1));
    await waitFor(() => expect(within(list).queryByText(/Not downloaded/)).toBeNull());
    expect(within(list).getAllByRole('listitem')).toHaveLength(3);
    expect(screen.getByRole('button', { name: 'Download All' }).hasAttribute('disabled')).toBe(true);

    fireEvent.click(within(list).getByText('new.txt'));
    const save = screen.getByRole('region', { name: 'new.txt' });
    expect(save.textContent).toContain('2.0 KB');
    fireEvent.click(within(save).getByRole('button', { name: 'Save File' }));
    await waitFor(() => expect(click).toHaveBeenCalledTimes(1));
    expect(fake.gets).toBe(1);
    const blob = created.mock.calls[0][0];
    expect(Array.from(new Uint8Array(await blob.arrayBuffer()))).toEqual([9, 8, 7]);
  });

  it('downloads one pending file from its row', async () => {
    const fake = renderPage({
      pending: [
        {
          $typeName: 'bitdrive.v1.PendingFile',
          txid: 'ef'.repeat(32),
          encrypted: false,
          timestamp: 1,
          fileType: 'txt',
          filename: 'pending.txt',
        },
      ],
    });
    const list = await screen.findByRole('list', { name: 'My Files' });
    fireEvent.click(await within(list).findByRole('button', { name: 'Download' }));
    await waitFor(() => expect(fake.downloads).toBe(1));
  });

  it('keeps the draft across the store tabs and scans again on a new indexed block', async () => {
    const fake = renderPage();
    press('Store');
    const panel = screen.getByRole('region', { name: 'Store' });
    fireEvent.change(within(panel).getByPlaceholderText('Write anything here...'), { target: { value: 'draft' } });
    fireEvent.click(within(panel).getByRole('tab', { name: /^File/ }));
    await waitFor(() => expect(fake.scans).toBe(1));
    act(() => fake.tip('a'));
    act(() => fake.tip('b'));
    await waitFor(() => expect(fake.scans).toBe(2));
    press('Scan');
    await waitFor(() => expect(fake.scans).toBe(3));
    fireEvent.click(within(panel).getByRole('tab', { name: /^Text/ }));
    expect(within(panel).getByPlaceholderText<HTMLTextAreaElement>('Write anything here...').value).toBe('draft');
  });

  it('shows the empty state', async () => {
    renderPage();
    expect(await screen.findByText('No files downloaded yet')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Download All' }).hasAttribute('disabled')).toBe(true);
  });
});
