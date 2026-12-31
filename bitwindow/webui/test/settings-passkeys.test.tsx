import { create } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Settings } from '@/components/settings';
import { type Passkey, PasskeySchema } from '@/gen/web/v1/passkey_pb';

const fake = vi.hoisted(() => ({
  passkeys: [] as Passkey[],
  added: [] as string[],
  deleted: [] as Uint8Array[],
  section: 'passkeys',
}));

vi.mock('@/lib/mode', async (original) => ({
  ...(await original<typeof import('@/lib/mode')>()),
  appMode: 'public',
  publicMode: true,
}));

vi.mock('@/lib/rpc', async (original) => ({
  ...(await original<typeof import('@/lib/rpc')>()),
  useSignedIn: () => true,
  usePublicSession: () => ({
    vault: () => ({
      listPasskeys: async () => fake.passkeys,
      addPasskey: async (name: string) => {
        fake.added.push(name);
        fake.passkeys = [...fake.passkeys, passkey(name, 3, false)];
      },
    }),
    deletePasskey: async (id: Uint8Array) => {
      fake.deleted.push(id);
      fake.passkeys = fake.passkeys.filter((p) => p.credentialId[0] !== id[0]);
    },
  }),
}));

vi.mock('@/lib/queries', async (original) => ({
  ...(await original<typeof import('@/lib/queries')>()),
  useNodeMode: () => ({ data: undefined }),
  useNetwork: () => ({ id: 'signet', name: 'Signet' }),
}));

vi.mock('@/components/settings-soft-forks', async (original) => ({
  ...(await original<typeof import('@/components/settings-soft-forks')>()),
  useSoftForkStatuses: () => ({ status: () => ({ label: 'Enforcing' }) }),
}));

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ replace: vi.fn(), push: vi.fn(), back: vi.fn() }),
  usePathname: () => '/settings',
  useSearchParams: () => new URLSearchParams(`section=${fake.section}`),
}));

function passkey(name: string, id: number, current: boolean): Passkey {
  return create(PasskeySchema, {
    credentialId: new Uint8Array([id]),
    credentialName: name,
    createdAt: timestampFromDate(new Date(2026, 11, id === 1 ? 3 : 12)),
    current,
  });
}

function show() {
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <Settings />
    </QueryClientProvider>,
  );
}

const panel = () => within(screen.getByRole('complementary', { name: 'Panel' }));

beforeEach(() => {
  fake.passkeys = [passkey('MacBook Pro', 1, true), passkey('iPhone', 2, false)];
  fake.added = [];
  fake.deleted = [];
  fake.section = 'passkeys';
});

afterEach(cleanup);

describe('passkeys settings', () => {
  it('shows the section after Wallet with the count, and marks this session', async () => {
    show();
    const nav = within(screen.getByRole('navigation', { name: 'Settings sections' }));
    expect(nav.getAllByRole('button').map((b) => b.textContent)).toEqual([
      expect.stringContaining('Soft Forks'),
      expect.stringContaining('Wallet'),
      expect.stringContaining('Passkeys'),
      expect.stringContaining('Appearance'),
      expect.stringContaining('About'),
    ]);
    await waitFor(() => expect(nav.getByText('2 passkeys')).toBeTruthy());
    expect(panel().getByText('Saved passkeys')).toBeTruthy();
    expect(panel().getByText('Added 3 Dec 2026 · This session')).toBeTruthy();
    expect(panel().getByText('Added 12 Dec 2026')).toBeTruthy();
  });

  it('adds a passkey and shows it in the list', async () => {
    show();
    fireEvent.click(await panel().findByText('Add passkey'));
    fireEvent.change(panel().getByPlaceholderText('Work laptop'), { target: { value: 'Work laptop' } });
    fireEvent.click(panel().getByRole('button', { name: 'Add passkey' }));
    await waitFor(() => expect(panel().getByText('Saved passkeys')).toBeTruthy());
    expect(fake.added).toEqual(['Work laptop']);
    expect(await panel().findByText('Work laptop')).toBeTruthy();
  });

  it('removes a passkey after the confirm', async () => {
    show();
    fireEvent.click(await panel().findByText('iPhone'));
    expect(panel().getByText('12 Dec 2026')).toBeTruthy();
    fireEvent.click(panel().getByText('Remove passkey'));
    expect(panel().getByText('Remove iPhone?')).toBeTruthy();
    fireEvent.click(panel().getByRole('button', { name: 'Remove passkey' }));
    await waitFor(() => expect(panel().getByText('Saved passkeys')).toBeTruthy());
    expect(fake.deleted.map((id) => id[0])).toEqual([2]);
    await waitFor(() => expect(panel().queryByText('iPhone')).toBeNull());
  });

  it('turns off Remove for the last passkey', async () => {
    fake.passkeys = [passkey('MacBook Pro', 1, true)];
    show();
    await waitFor(() => expect(screen.getByText('1 passkey')).toBeTruthy());
    fireEvent.click(panel().getByText('MacBook Pro'));
    expect(panel().getByText('Your account needs at least one passkey.')).toBeTruthy();
    expect(panel().queryByRole('button', { name: /Remove passkey/ })).toBeNull();
  });
});
