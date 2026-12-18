import { create } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { BitDrivePage } from '@/components/bitdrive';
import { encodeWalletPassword, walletPasswordHeader } from '@/components/wallet-password';
import { type BitDriveFile, BitDriveFileSchema, BitDriveService, type PendingFile } from '@/gen/bitdrive/v1/bitdrive_pb';
import {
  canStore,
  fileDate,
  fileSizeError,
  fileSizeText,
  filesSubtitle,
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
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/bitdrive',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
});

const good = encodeWalletPassword('secret');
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

type Stored = { content: Uint8Array; filename: string; mimeType: string; encrypt: boolean; fee: bigint; header: string | null };

type Fake = {
  stored: Stored[];
  files: BitDriveFile[];
  pending: PendingFile[];
  contents: Map<bigint, Uint8Array>;
  downloads: (string | null)[];
  gets: (string | null)[];
  scans: number;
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
    downloads: [],
    gets: [],
    scans: 0,
    tip: (hash) => {
      tips.push(hash);
      wake();
    },
    ...fake,
  };
  const check = (header: string | null) => {
    if (header !== good) {
      throw new ConnectError('wrong wallet password', Code.PermissionDenied);
    }
  };
  const transport = createRouterTransport(({ service }) => {
    service(BitDriveService, {
      listFiles: () => ({ files: state.files }),
      scanForFiles: () => {
        state.scans += 1;
        return { pendingFiles: state.pending, totalScanned: state.pending.length };
      },
      storeFile: (req, ctx) => {
        const header = ctx.requestHeader.get(walletPasswordHeader);
        state.stored.push({
          content: req.content,
          filename: req.filename,
          mimeType: req.mimeType,
          encrypt: req.encrypt,
          fee: req.feeSatPerVbyte,
          header,
        });
        check(header);
        return { txid: 'ab'.repeat(32), fileType: 'txt', encrypted: req.encrypt };
      },
      downloadPendingFiles: (_req, ctx) => {
        const header = ctx.requestHeader.get(walletPasswordHeader);
        state.downloads.push(header);
        check(header);
        const count = state.pending.length;
        state.files = [...state.files, ...state.pending.map((p, i) => file(BigInt(100 + i), p.filename, day(17)))];
        state.pending = [];
        return { downloadedCount: count, failedCount: 0 };
      },
      getFile: (req, ctx) => {
        const header = ctx.requestHeader.get(walletPasswordHeader);
        state.gets.push(header);
        check(header);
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

function phoneWidth() {
  return vi.spyOn(window, 'matchMedia').mockImplementation(
    (query: string) =>
      ({ matches: true, media: query, addEventListener: () => {}, removeEventListener: () => {} }) as unknown as MediaQueryList,
  );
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

const press = (name: string | RegExp) => fireEvent.click(screen.getByRole('button', { name }));
const typeIn = (label: string, value: string) => fireEvent.change(screen.getByLabelText(label), { target: { value } });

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
    expect(filesSubtitle(2, 0)).toBe('2 files downloaded');
    expect(filesSubtitle(2, 3)).toBe('2 files downloaded, 3 pending');
  });
});

describe('BitDrivePage', () => {
  it('stores text with the wallet password', async () => {
    const fake = renderPage();
    expect(screen.getByRole('button', { name: /^Store on / }).hasAttribute('disabled')).toBe(true);
    typeIn('Text to store', 'hello chain');
    typeIn('Wallet password', 'wrong');
    press(/^Store on /);
    expect((await screen.findByRole('alert')).textContent).toBe('Failed to store content: wrong wallet password');

    typeIn('Wallet password', 'secret');
    press(/^Store on /);
    expect((await screen.findByRole('status')).textContent).toContain(`Transaction ID: ${'ab'.repeat(32)}`);
    expect(fake.stored).toHaveLength(2);
    const sent = fake.stored[1];
    expect(new TextDecoder().decode(sent.content)).toBe('hello chain');
    expect([sent.filename, sent.mimeType, sent.encrypt, sent.fee, sent.header]).toEqual(['text.txt', 'text/plain', true, 1n, good]);
    expect((screen.getByLabelText('Text to store') as HTMLTextAreaElement).value).toBe('');
  });

  it('stores a picked file with the advanced settings', async () => {
    const fake = renderPage();
    await pick(new File([new Uint8Array(maxContentBytes + 1)], 'big.bin'));
    expect(screen.getByText(fileSizeError)).toBeTruthy();

    typeIn('Text to store', 'dropped');
    await pick(new File([new Uint8Array([0, 255, 7])], 'photo.png'));
    expect(screen.getByText('photo.png')).toBeTruthy();
    expect((screen.getByLabelText('Text to store') as HTMLTextAreaElement).value).toBe('');

    press('Advanced settings');
    fireEvent.click(screen.getByRole('checkbox', { name: 'Encrypt content (uses your wallet key)' }));
    press('Raise fee rate');
    press('Raise fee rate');
    press('Lower fee rate');
    expect((screen.getByLabelText('Fee rate (sat/vB)') as HTMLInputElement).value).toBe('2');
    typeIn('Fee rate (sat/vB)', '0');
    expect(screen.getByRole('button', { name: /^Store on / }).hasAttribute('disabled')).toBe(true);
    typeIn('Fee rate (sat/vB)', '2');

    typeIn('Wallet password', 'secret');
    press(/^Store on /);
    await screen.findByRole('status');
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
    fireEvent.click(screen.getByRole('tab', { name: 'My Files' }));
    const table = await screen.findByRole('table', { name: 'BitDrive files' });
    await waitFor(() => expect(within(table).getAllByRole('row')).toHaveLength(3));
    const rows = within(table).getAllByRole('row').slice(1);
    expect(rows[0].textContent).toContain('new.txt');
    expect(rows[0].textContent).toContain(formatDay(day(9)));
    expect(rows[0].textContent).toContain('2.0 KB');
    expect(await screen.findByText('2 files downloaded, 1 pending')).toBeTruthy();

    press('More actions');
    fireEvent.click(screen.getByRole('menuitem', { name: 'Download all' }));
    const download = screen.getByRole('dialog', { name: 'Download all' });
    expect(download.textContent).toContain('1 pending file');
    fireEvent.change(within(download).getByLabelText('Wallet password'), { target: { value: 'secret' } });
    fireEvent.click(within(download).getByRole('button', { name: 'Download all' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(fake.downloads).toEqual([good]);
    expect(await screen.findByText('3 files downloaded')).toBeTruthy();

    fireEvent.click(within(table).getByText('new.txt'));
    const save = screen.getByRole('dialog', { name: 'Save File' });
    fireEvent.change(within(save).getByLabelText('Wallet password'), { target: { value: 'nope' } });
    fireEvent.click(within(save).getByRole('button', { name: 'Save File' }));
    expect((await within(save).findByRole('alert')).textContent).toBe('wrong wallet password');
    fireEvent.change(within(save).getByLabelText('Wallet password'), { target: { value: 'secret' } });
    fireEvent.click(within(save).getByRole('button', { name: 'Save File' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(fake.gets).toEqual([encodeWalletPassword('nope'), good]);
    expect(click).toHaveBeenCalledTimes(1);
    const blob = created.mock.calls[0][0];
    expect(Array.from(new Uint8Array(await blob.arrayBuffer()))).toEqual([9, 8, 7]);
  });

  it('shows the empty files list and a phone list', async () => {
    phoneWidth();
    renderPage({ files: [file(1n, 'only.txt', day(3))] });
    expect(screen.getByRole('heading', { name: /^Store Data on .* Forever$/ })).toBeTruthy();
    expect(screen.getByRole('heading', { name: 'How It Works' })).toBeTruthy();
    fireEvent.click(screen.getByRole('tab', { name: 'My Files' }));
    const list = await screen.findByRole('list', { name: 'BitDrive files' });
    expect(list.textContent).toContain('only.txt');
    expect(screen.getByRole('button', { name: 'Download all' }).hasAttribute('disabled')).toBe(true);
    fireEvent.click(within(list).getByRole('button'));
    expect(screen.getByRole('dialog', { name: 'Save File' })).toBeTruthy();
  });

  it('keeps the draft across tabs and scans again on a new indexed block', async () => {
    const fake = renderPage();
    typeIn('Text to store', 'draft');
    fireEvent.click(screen.getByRole('tab', { name: 'My Files' }));
    await screen.findByText('0 files downloaded');
    await waitFor(() => expect(fake.scans).toBe(1));
    act(() => fake.tip('a'));
    act(() => fake.tip('b'));
    await waitFor(() => expect(fake.scans).toBe(2));
    fireEvent.click(screen.getByRole('tab', { name: 'Store' }));
    expect((screen.getByLabelText('Text to store') as HTMLTextAreaElement).value).toBe('draft');
  });

  it('shows the empty state', async () => {
    renderPage();
    fireEvent.click(screen.getByRole('tab', { name: 'My Files' }));
    expect(await screen.findByText('No files downloaded yet')).toBeTruthy();
    expect(screen.getByText('0 files downloaded')).toBeTruthy();
  });
});
