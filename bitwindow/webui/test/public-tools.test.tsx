import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { Converter } from '@/components/converter';
import { HashCalculator } from '@/components/hash-calculator';
import { Learn } from '@/components/learn';
import { ChainMerchantsPage } from '@/components/merchants';
import { UtilsService } from '@/gen/utils/v1/utils_pb';
import { RpcProvider } from '@/lib/rpc';
import { browserNodeProcedures, browserNodeTransport } from '@/lib/wallet/browser-node';
import type { PublicSession } from '@/lib/wallet/public-session';
import { publicNodeTransport } from '@/lib/wallet/public-transport';

let search = '';
vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ back: vi.fn(), push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/learn',
  useSearchParams: () => new URLSearchParams(search),
}));

afterEach(() => {
  cleanup();
  search = '';
});

const session = {
  walletNetwork: async () => 'signet',
  snapshot: () => ({ status: 'loading' }),
  settled: async () => {},
} as unknown as PublicSession;

const block100000 = [
  '8c14f0db3df150123e6f3dbbf30f8b955a8249b62ac1d1ff16284aefa3d06d87',
  'fff2525b8931402dd09222c50775608f75787bd2b87e56995a7bdd30f79702c4',
  '6359f0868171b1d194cbee1af2f16ea598ae8fad666d9b012c8ed2b79a236ec4',
  'e9a66845e05d5abc0ad04ec80f774a7e585c6e8db975962d069a522137b80c1d',
];

/** The page with the transport of public mode: the browser answers its procedures and refuses the others. */
function renderPublic(page: ReactNode) {
  const wallet = browserNodeTransport(session);
  const server = createRouterTransport(() => {});
  const node = publicNodeTransport({ wallet, local: browserNodeProcedures, server });
  render(
    <RpcProvider transport={node} bitwindowdTransport={node}>
      {page}
    </RpcProvider>,
  );
}

const noPublicError = () => expect(document.body.textContent ?? '').not.toMatch(/public mode has no/i);

describe('More tool pages in public mode', () => {
  it('calculates a Merkle tree in the browser', async () => {
    search = 'tool=merkle-tree';
    renderPublic(<Learn groups={[]} />);
    fireEvent.change(screen.getByRole('textbox'), { target: { value: block100000.join('\n') } });
    fireEvent.click(screen.getByRole('button', { name: 'Calculate Merkle Tree' }));
    expect((await screen.findAllByText(/f3e94742/)).length).toBeGreaterThan(0);
    noPublicError();
  });

  it('converts a key in the browser on the network of the server', async () => {
    renderPublic(<Converter />);
    fireEvent.change(screen.getByPlaceholderText('Paste an address, key, hash or text'), {
      target: { value: '0000000000000000000000000000000000000000000000000000000000000001' },
    });
    expect(await screen.findByText('tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx', {}, { timeout: 3000 })).toBeTruthy();
    noPublicError();
  });

  it('opens the Learn tools, the hash calculator and the merchants with no node call', async () => {
    renderPublic(<Learn groups={[]} />);
    expect(screen.getByText('Merkle Tree')).toBeTruthy();
    cleanup();
    renderPublic(<HashCalculator />);
    fireEvent.change(screen.getByPlaceholderText('Enter text to hash'), { target: { value: 'abc' } });
    await waitFor(() => expect(document.body.textContent).toContain('ba7816bf'));
    noPublicError();
    cleanup();
    renderPublic(<ChainMerchantsPage />);
    await new Promise((r) => setTimeout(r, 50));
    noPublicError();
  });

  it('refuses a node call that the browser does not answer', async () => {
    const wallet = createRouterTransport(() => {});
    const node = publicNodeTransport({ wallet, local: browserNodeProcedures, server: wallet });
    const call = node.unary(UtilsService.method.generatePaperWallet, undefined, undefined, undefined, {}, undefined);
    await expect(call).rejects.toMatchObject({ code: Code.Unimplemented });
    await expect(call).rejects.toBeInstanceOf(ConnectError);
  });
});
